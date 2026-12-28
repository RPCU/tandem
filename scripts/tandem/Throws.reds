// Thrown objects between players (docs/architecture/combat-coverage.md,
// "Throws"): grenades, throwing knives and axes, arm launcher rounds and
// smart weapons' guided rounds.
//
// The thrower's game owns the real object: its flight, its bounces, its
// hits and its explosion, decided as in single player (hits on proxies go to
// the host as strikes, on another V as AreaHit while friendly fire is on).
// Every other game launches a copy of it from the thrower's puppet, with the
// thrower's origin and velocity (proto::Throw), so it flies the same arc on
// the same geometry, and ends it where and how the real one ended
// (proto::ThrowEnd: exploded, stuck, picked up). A copy deals no damage: a
// remote V's puppet never does on our game (TandemOutcomes.IsRemoteComputed).
// What a copy does besides damage stays: its explosion's look and sound, the
// grenade marker on the HUD, its smoke's vision blocker and its stimuli,
// which on the host are what its NPCs see and hear of a guest's grenade.
// A copy's fuse is held: it explodes when the real one did, where it did.
// A grenade's path is said as it flies (proto::ThrowPath, four times a
// second, and at each bounce: its collision only queues the place, the
// tick says it): a copy that strayed from it (it bounced off something one game
// alone has) is put back on the real one's path.
//
// The host also sends its NPCs' grenades and thrown knives (kThrowByNpc),
// launched on the guests from the NPC's proxy: the damage is the host's
// (PlayerHit). An NPC's knife (ThrowableKnifeNPC, an item thrown from its
// hand as a grenade is: AISubActionThrowItem.ThrowItem) flies from the
// proxy's hand along the real one's course and stops where it stuck; it
// is never caught by a V here, whose hit is the owner's to say. An NPC's
// launcher fires through its weapon (AIWeapon.Fire): its rounds are its
// shots (NpcShot, NpcShotAt), drawn from the proxy's weapon.
//
// A thrown knife is retrieved by its owner only: the real one lies in the
// owner's world (vanilla's pickup), the copies refuse every interaction and
// go when the owner picks it up.

public class TandemThrowCopy {
  public let player: Uint32;
  public let id: Uint32;
  public let kind: Int32;
  public let flags: Int32;
  public let item: TweakDBID;
  public let origin: Vector4;
  public let velocity: Vector4;
  public let npc: Uint32;
  public let at: Uint32;
  // When it arrived, and whether we gave the puppet the item to throw;
  // `sinceExact` the same exact (a velocity measured is a step over it).
  public let since: Float;
  public let sinceExact: Double;
  public let given: Bool;
  // How many of that grenade its thrower held before it was given (an NPC's
  // proxy: its own record's, its corpse's loot, never taken out).
  public let heldBefore: Int32;
  // The item given, by its own id: a knife or an axe is found by no other
  // (research loot.md §13.482); a grenade's is its stack's.
  public let givenItem: ItemID;
  // A launcher round: the thrower's round put on the puppet's arm.
  public let fitted: Bool;
  public let launched: Bool;
  public let launchedAt: Float;
  // The copy, once it exists (knives and rounds: when their projectile
  // reports in, TandemThrows.Bind).
  public let object: wref<ItemObject>;
  public let bound: Bool;
  // Its end, when it came before the copy existed. A knife stuck (1) is
  // kept until its owner picks it up (2): its copy goes then.
  public let ended: Bool;
  public let endHow: Int32;
  public let endAt: Vector4;
  public let endedAt: Float;
  // Its end was played on the copy (a grenade not yet set up by its launch
  // event takes none: Finish is tried again on the tick).
  public let finished: Bool;
}

// What a projectile's hook (its entity's events, on job threads) or our V's
// weapon state machine (V's update job) saw, handed to the tick
// (TandemObjectKind.Throw; TandemThrows.Drain acts on it): the hooks only
// read and queue (research engine/re.md §13.229).
public class TandemThrowNews {
  // The projectile, or the smart weapon that fired.
  // held: by the queue, until the tick takes it (a frame at most)
  public let object: ref<ItemObject>;
  // -1: it left the hand; -2: a smart round fired; 0 exploded, 1 stuck,
  // 2 gone: its end.
  public let end: Int32;
  public let kind: Int32;
  public let flags: Int32;
  public let item: TweakDBID;
  public let origin: Vector4;
  public let velocity: Vector4;
  // Where the object was and when (engine time), as the hook ran.
  public let position: Vector4;
  public let since: Float;
  public let sinceExact: Double;
  public let owner: wref<GameObject>;
  public let target: wref<GameObject>;
  // A smart round's target: a shared NPC or a V.
  public let npc: Uint32;
  public let at: Uint32;
  public let left: Bool;
}

// One of our real objects in flight, for its path (ThrowPath).
public class TandemThrowTrack {
  // Whether its path is said at all (grenades: what bounces and rolls).
  public let says: Bool;
  public let lastPosition: Vector4;
  public let lastAt: Float;
  // The same, exact: its velocity is a step over it.
  public let lastExact: Double;
  public let saidAt: Float;
  // It lay still when last said.
  public let resting: Bool;
  public let said: Int32;
  // A bounce not said yet: where and when (engine time).
  public let bounced: Bool;
  public let bounceAt: Vector4;
  public let bounceTime: Float;
  public let bounceSaidAt: Float;
}

// The grenades a thrower was given for its copies (LaunchGrenade: one a
// throw), to leave its inventory once its last copy of that kind is over.
public class TandemSpentGrenade {
  public let thrower: EntityID;
  public let item: TweakDBID;
  public let id: ItemID;
  public let at: Float;
  // What stays in its inventory (-1: none, a puppet's: every one goes).
  public let keep: Int32;
}

public class TandemThrows {
  private let m_game: GameInstance;
  // Ours: the real objects in flight and their numbers.
  private let m_next: Uint32;
  private let m_ours: array<wref<ItemObject>>;
  private let m_ourIds: array<Uint32>;
  private let m_ourStuck: array<Bool>;
  private let m_ourTracks: array<ref<TandemThrowTrack>>;
  private let m_pathsSaid: Int32;
  private let m_bouncesSaid: Int32;
  private let m_pathsFixed: Int32;
  // Ours whose launch velocity the game did not give: measured over the
  // first frames (where it was, when).
  private let m_measuring: array<ref<TandemThrowCopy>>;
  private let m_measuringObject: array<wref<ItemObject>>;
  // The others': their copies here.
  private let m_copies: array<ref<TandemThrowCopy>>;
  private let m_copyIds: array<EntityID>;
  private let m_spent: array<ref<TandemSpentGrenade>>;
  private let m_logged: array<CName>;

  public static func Of(game: GameInstance) -> ref<TandemThrows> {
    let outcomes = TandemOutcomes.Of(game);
    return IsDefined(outcomes) ? outcomes.Throws() : null;
  }

  public static func GrenadeKind() -> Int32 {
    return 0;
  }

  public static func KnifeKind() -> Int32 {
    return 1;
  }

  public static func LauncherKind() -> Int32 {
    return 2;
  }

  public static func SmartKind() -> Int32 {
    return 3;
  }

  // proto::kThrow*
  public static func StickyFlag() -> Int32 {
    return 1;
  }

  public static func HomingFlag() -> Int32 {
    return 2;
  }

  // A launcher round's action: charged, or quick (neither: the game read
  // none on the thrower's own, and its copy flies as that one did).
  public static func ChargedFlag() -> Int32 {
    return 4;
  }

  public static func QuickFlag() -> Int32 {
    return 8;
  }

  public static func ByNpcFlag() -> Int32 {
    return 16;
  }

  // A smart round of the weapon in the left hand (a dual wielding V).
  public static func LeftHandFlag() -> Int32 {
    return 32;
  }

  public func Start(game: GameInstance) -> Void {
    this.m_game = game;
    this.m_next = 1u;
  }

  private func Now() -> Float {
    return EngineTime.ToFloat(GameInstance.GetEngineTime(this.m_game));
  }

  private func System() -> ref<TandemSystem> {
    return GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"TandemSystem") as TandemSystem;
  }

  private func Once(key: CName, text: String) -> Void {
    if !ArrayContains(this.m_logged, key) {
      ArrayPush(this.m_logged, key);
      TandemNative.Log(text);
    }
  }

  // ---- who is who ----

  public static func IsOurs(game: GameInstance, owner: wref<GameObject>) -> Bool {
    let player = GetPlayer(game);
    return IsDefined(owner) && IsDefined(player) && owner.GetEntityID() == player.GetEntityID();
  }

  // The session's number for a target: a shared NPC, ours or a proxy.
  public static func NpcOf(game: GameInstance, target: wref<GameObject>) -> Uint32 {
    if !IsDefined(target) {
      return 0u;
    }
    let system = TandemCombat.System(game);
    if !IsDefined(system) {
      return 0u;
    }
    return system.SharedNpcOf(target.GetEntityID());
  }

  // ...or a V: ours (TandemNative.You()), or another's puppet.
  public static func PlayerOf(game: GameInstance, target: wref<GameObject>) -> Uint32 {
    if !IsDefined(target) {
      return 0u;
    }
    if TandemThrows.IsOurs(game, target) {
      return TandemNative.You();
    }
    return TandemCombat.PuppetPlayer(game, target);
  }

  // What a throw homes on, here.
  private func TargetOf(npc: Uint32, at: Uint32) -> ref<GameObject> {
    let system = this.System();
    if !IsDefined(system) {
      return null;
    }
    if npc != 0u {
      let npcs = system.NpcsSync();
      return IsDefined(npcs) ? GameInstance.FindEntityByID(this.m_game, npcs.EntityOfNpc(npc)) as GameObject : null;
    }
    if at != 0u {
      return at == system.You() ? GetPlayer(this.m_game) : system.PuppetOf(at);
    }
    return null;
  }

  // ---- ours: the real objects ----

  // ---- the hooks' news (any thread) to the tick ----

  // A projectile left a hand (its OnShoot or OnShootTarget, on whatever
  // thread): queued with what the hook read, acted on by Drain.
  public static func QueueShot(object: ref<ItemObject>, eventData: ref<gameprojectileShootEvent>, kind: Int32, flags: Int32, item: TweakDBID) -> Void {
    let news = new TandemThrowNews();
    news.object = object;
    news.end = -1;
    news.kind = kind;
    news.flags = flags;
    news.item = item;
    news.origin = eventData.startPoint;
    news.velocity = eventData.startVelocity;
    news.position = object.GetWorldPosition();
    news.since = EngineTime.ToFloat(GameInstance.GetEngineTime(object.GetGame()));
    news.sinceExact = TandemClock.RealSeconds(object.GetGame());
    news.owner = eventData.owner;
    if IsDefined(eventData.params.trackedTargetComponent) {
      news.target = eventData.params.trackedTargetComponent.GetEntity() as GameObject;
    }
    TandemStreaming.QueueObject(TandemObjectKind.Throw(), news, 0.0, 0.0);
  }

  // A projectile ended (how: 0 exploded, 1 stuck, 2 gone), on whatever
  // thread: Drain says it when it is one of ours.
  public static func QueueEnd(object: ref<ItemObject>, how: Int32) -> Void {
    let news = new TandemThrowNews();
    news.object = object;
    news.end = how;
    news.position = object.GetWorldPosition();
    TandemStreaming.QueueObject(TandemObjectKind.Throw(), news, 0.0, 0.0);
  }

  // Every frame of the session, first: what the hooks queued, in order (a
  // throw before its end).
  private func Drain() -> Void {
    for queued in TandemStreaming.TakeObjects(TandemObjectKind.Throw()) {
      let news = queued.object as TandemThrowNews;
      if IsDefined(news) && IsDefined(news.object) {
        if news.end == -1 {
          this.Shot(news);
        } else if news.end == -2 {
          this.SendSmart(news);
        } else if this.IsOurObject(news.object) {
          this.OnOurEnd(news.object, news.end, news.position);
        }
      }
    }
  }

  // A projectile that left a hand: ours, our NPC's grenade or knife (an
  // NPC we run: the host's, or a guest's own, regions.md), or a puppet's
  // copy to bind. A proxy's own throw is a copy (ours bound at its launch).
  private func Shot(news: ref<TandemThrowNews>) -> Void {
    if TandemThrows.IsOurs(this.m_game, news.owner) {
      this.OnOurThrow(news);
      return;
    }
    let npc = TandemThrows.NpcOf(this.m_game, news.owner);
    if npc != 0u {
      if TandemThrows.ByNpcKind(news.kind) && TandemOwn.Npc(this.m_game, npc) {
        this.OnNpcThrow(news, npc);
      }
    } else if news.kind != TandemThrows.GrenadeKind() && TandemCombat.PuppetPlayer(this.m_game, news.owner) != 0u {
      this.Bind(news.object, news.owner);
    }
  }

  // What an NPC throws that the others see: a grenade, a knife.
  public static func ByNpcKind(kind: Int32) -> Bool {
    return kind == TandemThrows.GrenadeKind() || kind == TandemThrows.KnifeKind();
  }

  // A copy whose item its thrower is given in the left hand and launched
  // from there (LaunchFromHand): a grenade, or an NPC's knife.
  public static func FromHand(copy: ref<TandemThrowCopy>) -> Bool {
    return copy.kind == TandemThrows.GrenadeKind() || (copy.kind == TandemThrows.KnifeKind() && (copy.flags & TandemThrows.ByNpcFlag()) != 0);
  }

  // Our V's grenade, knife or launcher round left the hand (its OnShoot).
  private func OnOurThrow(news: ref<TandemThrowNews>) -> Void {
    let prevention = GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"PreventionSystem") as PreventionSystem;
    if IsDefined(prevention) {
      prevention.TandemThrew();
    }
    let object = news.object;
    let copy = new TandemThrowCopy();
    copy.id = this.m_next;
    this.m_next += 1u;
    copy.kind = news.kind;
    copy.flags = news.flags;
    copy.item = news.item;
    copy.origin = Vector4.IsZero(news.origin) ? news.position : news.origin;
    copy.velocity = news.velocity;
    copy.npc = TandemThrows.NpcOf(this.m_game, news.target);
    copy.at = copy.npc == 0u ? TandemThrows.PlayerOf(this.m_game, news.target) : 0u;
    copy.since = news.since;
    copy.sinceExact = news.sinceExact;
    ArrayPush(this.m_ours, object);
    ArrayPush(this.m_ourIds, copy.id);
    ArrayPush(this.m_ourStuck, false);
    ArrayPush(this.m_ourTracks, this.Track(news.position, copy.kind, copy.since, copy.sinceExact));
    if Vector4.Length(news.velocity) < 0.5 {
      // The game gave no velocity: measured over the next frames.
      ArrayPush(this.m_measuring, copy);
      ArrayPush(this.m_measuringObject, object);
      return;
    }
    this.SendOurs(copy);
  }

  // The host's NPC threw a grenade or a knife: the guests launch it from
  // its proxy.
  private func OnNpcThrow(news: ref<TandemThrowNews>, npc: Uint32) -> Void {
    let object = news.object;
    let copy = new TandemThrowCopy();
    copy.id = this.m_next;
    this.m_next += 1u;
    copy.kind = news.kind;
    copy.flags = news.flags | TandemThrows.ByNpcFlag();
    copy.item = news.item;
    copy.origin = Vector4.IsZero(news.origin) ? news.position : news.origin;
    copy.velocity = news.velocity;
    copy.npc = npc;
    copy.since = news.since;
    copy.sinceExact = news.sinceExact;
    ArrayPush(this.m_ours, object);
    ArrayPush(this.m_ourIds, copy.id);
    ArrayPush(this.m_ourStuck, false);
    ArrayPush(this.m_ourTracks, this.Track(news.position, copy.kind, copy.since, copy.sinceExact));
    if Vector4.Length(news.velocity) < 0.5 {
      ArrayPush(this.m_measuring, copy);
      ArrayPush(this.m_measuringObject, object);
      return;
    }
    this.SendOurs(copy);
  }

  // `at`: where the object was at `now`.
  private func Track(at: Vector4, kind: Int32, now: Float, exact: Double) -> ref<TandemThrowTrack> {
    let track = new TandemThrowTrack();
    track.says = kind == TandemThrows.GrenadeKind();
    track.lastPosition = at;
    track.lastAt = now;
    track.lastExact = exact;
    track.saidAt = now;
    return track;
  }

  // proto::kThrowPathHz: a path sample this often while it flies.
  public static func PathGap() -> Float {
    return 0.25;
  }

  // A bounce is said once its new course is measured: this long after it.
  public static func BounceGap() -> Float {
    return 0.04;
  }

  // A rolling grenade touches the ground every frame: a bounce is said at
  // most this often an object (proto::ThrowPath's budget: the referee's 24
  // a second with the 4 of PathGap).
  public static func BounceEvery() -> Float {
    return 0.15;
  }

  // Our grenades' bounces since the last frame (BaseGrenade.OnCollision
  // queued them: it may run on a job thread): kept on their track.
  private func TakeBounces(now: Float) -> Void {
    for bounce in TandemStreaming.TakePoints(TandemPointKind.ThrowBounce()) {
      let i = 0;
      while i < ArraySize(this.m_ours) {
        let object = this.m_ours[i];
        if IsDefined(object) && object.GetEntityID() == bounce.entity {
          let track = this.m_ourTracks[i];
          if track.says && !this.m_ourStuck[i] && !track.bounced && !track.resting && (now - track.bounceSaidAt >= TandemThrows.BounceEvery() || now < track.bounceSaidAt) {
            let time = Cast<Float>(bounce.value) / 1000.0;
            track.bounced = true;
            track.bounceAt = Vector4(bounce.x, bounce.y, bounce.z, 1.0);
            // A time from another clock (engine time past 24 days): now.
            track.bounceTime = time <= now && now - time < 1.0 ? time : now;
          }
          i = ArraySize(this.m_ours);
        } else {
          i += 1;
        }
      }
    }
  }

  // Every frame: where each of our grenades is and how it moves, said
  // every PathGap while it flies, once more when it lies still, and at
  // each bounce: from the bounce's place, at the speed it left it with
  // (measured BounceGap later).
  private func SayPaths(now: Float) -> Void {
    this.TakeBounces(now);
    let i = 0;
    while i < ArraySize(this.m_ours) {
      let object = this.m_ours[i];
      let track = this.m_ourTracks[i];
      if IsDefined(object) && track.bounced && now - track.bounceTime >= TandemThrows.BounceGap() {
        track.bounced = false;
        let at = object.GetWorldPosition();
        let velocity = (at - track.bounceAt) / (now - track.bounceTime);
        if Vector4.Length(velocity) < 300.0 && !this.m_ourStuck[i] {
          if Vector4.Length(velocity) < 0.5 {
            velocity = Vector4(0.0, 0.0, 0.0, 0.0);
          }
          TandemFight.SendThrowPath(this.m_ourIds[i], track.bounceAt, velocity);
          track.saidAt = now;
          track.bounceSaidAt = now;
          track.resting = false;
          track.said += 1;
          this.m_pathsSaid += 1;
          this.m_bouncesSaid += 1;
        }
      }
      // Exact: a float clock moves by 1/128 s past 65 536 s (1/32 past
      // 262 144 s), as much as the step itself.
      let exact = TandemClock.RealSeconds(this.m_game);
      let step = TandemClock.Between(track.lastExact, exact);
      if IsDefined(object) && track.says && !this.m_ourStuck[i] && step >= 0.04 {
        let at = object.GetWorldPosition();
        let velocity = (at - track.lastPosition) / step;
        track.lastPosition = at;
        track.lastAt = now;
        track.lastExact = exact;
        let still = Vector4.Length(velocity) < 0.5;
        let due = now - track.saidAt >= TandemThrows.PathGap();
        // Lying still is said once; a throw measured at 300 m/s moved by a
        // teleport, not by flying.
        if due && !(still && track.resting) && Vector4.Length(velocity) < 300.0 {
          if still {
            velocity = Vector4(0.0, 0.0, 0.0, 0.0);
          }
          TandemFight.SendThrowPath(this.m_ourIds[i], at, velocity);
          track.saidAt = now;
          track.resting = still;
          track.said += 1;
          this.m_pathsSaid += 1;
          if track.said == 1 {
            TandemNative.LogDebug(s"throws: our throw \(this.m_ourIds[i])'s path is said as it flies (\(Vector4.Length(velocity)) m/s now)");
          }
        }
      }
      i += 1;
    }
  }

  private func SendOurs(copy: ref<TandemThrowCopy>) -> Void {
    TandemFight.SendThrow(copy.id, copy.kind, copy.flags, copy.item, copy.origin, copy.velocity, copy.npc, copy.at);
    this.Once(n"ours", s"throws: our throw \(copy.id) (kind \(copy.kind), flags \(copy.flags), \(TandemNames.Of(copy.item))) sent, at \(Vector4.Length(copy.velocity)) m/s");
  }

  // Our smart weapon fired: the round homes on what it is locked on, on the
  // others' games too (the shot's flash and sound go as a Shot). False: no
  // lock the others know (nothing locked, or an NPC they do not share): the
  // round is drawn as a plain one, to where it was aimed (Presence.reds).
  // `left`: the weapon is the one in our V's left hand (dual wielding).
  // Called by our V's weapon state machine (V's update job, a job thread):
  // it only reads and queues; the tick numbers and sends it (SendSmart).
  public func OnOurSmartShot(weapon: ref<WeaponObject>, left: Bool) -> Bool {
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) || !IsDefined(weapon) {
      return false;
    }
    let board = GameInstance.GetBlackboardSystem(this.m_game).Get(GetAllBlackboardDefs().UI_ActiveWeaponData);
    if !IsDefined(board) {
      return false;
    }
    let smart = FromVariant<ref<smartGunUIParameters>>(board.GetVariant(GetAllBlackboardDefs().UI_ActiveWeaponData.SmartGunParams));
    if !IsDefined(smart) {
      return false;
    }
    let chosen: wref<GameObject>;
    for target in smart.targets {
      let entity = GameInstance.FindEntityByID(this.m_game, target.entityID) as GameObject;
      if IsDefined(entity) && (!IsDefined(chosen) || target.isLocked) {
        chosen = entity;
        if target.isLocked {
          break;
        }
      }
    }
    let npc = TandemThrows.NpcOf(this.m_game, chosen);
    let at = npc == 0u ? TandemThrows.PlayerOf(this.m_game, chosen) : 0u;
    if npc == 0u && at == 0u {
      return false; // nothing locked that the others know
    }
    let news = new TandemThrowNews();
    news.object = weapon;
    news.end = -2;
    news.kind = TandemThrows.SmartKind();
    news.flags = TandemThrows.HomingFlag() + (left ? TandemThrows.LeftHandFlag() : 0);
    news.item = ItemID.GetTDBID(weapon.GetItemID());
    news.origin = weapon.GetWorldPosition();
    news.velocity = GameInstance.GetCameraSystem(this.m_game).GetActiveCameraForward();
    news.npc = npc;
    news.at = at;
    news.left = left;
    TandemStreaming.QueueObject(TandemObjectKind.Throw(), news, 0.0, 0.0);
    return true;
  }

  // Our smart round (OnOurSmartShot), numbered and sent on the tick.
  private func SendSmart(news: ref<TandemThrowNews>) -> Void {
    TandemFight.SendThrow(this.m_next, news.kind, news.flags, news.item, news.origin, news.velocity, news.npc, news.at);
    this.m_next += 1u;
    this.Once(n"smart", s"throws: our smart round at npc \(news.npc) / player \(news.at) sent");
    if news.left {
      this.Once(n"smartLeft", s"throws: our left hand's smart round at npc \(news.npc) / player \(news.at) sent");
    }
  }

  // Our real object ended (how: 0 exploded, 1 stuck, 2 gone), at `at`.
  private func OnOurEnd(object: ref<ItemObject>, how: Int32, at: Vector4) -> Void {
    let i = ArrayFindFirst(this.m_ours, object);
    if i < 0 {
      return;
    }
    // One that ended while its velocity was measured (point blank) is said
    // first: its end alone found no copy, which then lay 15 s, its fuse held.
    let m = ArrayFindFirst(this.m_measuringObject, object);
    if m >= 0 {
      let copy = this.m_measuring[m];
      let dt = TandemClock.Between(copy.sinceExact, TandemClock.RealSeconds(this.m_game));
      if dt >= 0.01 {
        copy.velocity = (at - copy.origin) / dt;
      }
      this.SendOurs(copy);
      ArrayErase(this.m_measuring, m);
      ArrayErase(this.m_measuringObject, m);
    }
    if how == 1 {
      // A knife stuck: said once, it stays ours until picked up.
      if this.m_ourStuck[i] {
        return;
      }
      this.m_ourStuck[i] = true;
      TandemFight.SendThrowEnd(this.m_ourIds[i], how, at);
      return;
    }
    TandemFight.SendThrowEnd(this.m_ourIds[i], how, at);
    this.Once(n"ourEnd", s"throws: our throw \(this.m_ourIds[i]) ended (\(how)), sent");
    // Our recon grenade's reveal goes to the linked (Comms.reds).
    let grenade = object as BaseGrenade;
    this.SayBlast(this.m_ourIds[i], grenade, how, at);
    if how == 0 && IsDefined(grenade) && TandemThrows.IsRecon(grenade) {
      let comms = TandemComms.Of(this.m_game);
      if IsDefined(comms) {
        comms.ReconRevealed(at, grenade.GetAttackRadius(), grenade.GetAttackDuration());
      }
    }
    ArrayErase(this.m_ours, i);
    ArrayErase(this.m_ourIds, i);
    ArrayErase(this.m_ourStuck, i);
    ArrayErase(this.m_ourTracks, i);
  }

  // Where our grenade went off, for who stands near it (friendly fire).
  private func SayBlast(id: Uint32, grenade: ref<BaseGrenade>, how: Int32, at: Vector4) -> Void {
    if how != 0 || !IsDefined(grenade) {
      return;
    }
    let system = TandemSystem.Of(this.m_game);
    let players = IsDefined(system) ? system.PuppetPlayers() : [];
    for player in players {
      let body = system.PuppetOf(player);
      if IsDefined(body) {
        TandemNative.LogDebug(s"throws: our grenade \(id) went off \(FloatToStringPrec(Vector4.Distance(body.GetWorldPosition(), at), 2)) m from player \(player), its radius \(FloatToStringPrec(grenade.GetAttackRadius(), 2)) m, its attack \(NameToString(TandemBladeTest.BlastOf(ItemID.GetTDBID(grenade.GetItemID()))))");
      }
    }
  }

  // A recon grenade (its record's ReconGrenade tag).
  public static func IsRecon(grenade: ref<BaseGrenade>) -> Bool {
    let record = TweakDBInterface.GetItemRecord(ItemID.GetTDBID(grenade.GetItemID()));
    return IsDefined(record) && record.TagsContains(n"ReconGrenade");
  }

  public func IsOurObject(object: ref<ItemObject>) -> Bool {
    return ArrayContains(this.m_ours, object);
  }

  private func Measure(now: Float) -> Void {
    let i = 0;
    while i < ArraySize(this.m_measuring) {
      let copy = this.m_measuring[i];
      let object = this.m_measuringObject[i];
      // Exact (a float clock past 262 144 s moves by 1/32 s: a 50 ms
      // measure read 31 or 62 ms).
      let dt = TandemClock.Between(copy.sinceExact, TandemClock.RealSeconds(this.m_game));
      if !IsDefined(object) || dt >= 0.05 {
        if IsDefined(object) && dt > 0.0 {
          copy.velocity = (object.GetWorldPosition() - copy.origin) / dt;
        }
        this.SendOurs(copy);
        ArrayErase(this.m_measuring, i);
        ArrayErase(this.m_measuringObject, i);
      } else {
        i += 1;
      }
    }
  }

  // ---- the others': copies ----

  // A copy here is never ours to pick up, and never hurts (its hits come
  // from a remote V's puppet: dropped, IsRemoteComputed).
  public func IsCopy(object: wref<GameObject>) -> Bool {
    return IsDefined(object) && ArrayContains(this.m_copyIds, object.GetEntityID());
  }

  public func Arrive(event: TandemFightEvent) -> Void {
    let copy = new TandemThrowCopy();
    copy.player = event.player;
    copy.id = event.id;
    copy.kind = event.level;
    copy.flags = event.flags;
    copy.item = event.attack;
    copy.origin = Vector4(event.x, event.y, event.z, 1.0);
    copy.velocity = Vector4(event.dx, event.dy, event.dz, 0.0);
    copy.npc = event.npc;
    copy.at = event.target;
    copy.since = this.Now();
    copy.sinceExact = TandemClock.RealSeconds(this.m_game);
    if copy.kind == TandemThrows.SmartKind() {
      // Fired at once or never: a late round is worth nothing.
      this.FireSmart(copy);
      return;
    }
    // The oldest makes room (a stuck knife kept 2 min for its owner's pickup,
    // most likely), ended here first: erased alone, it stayed in the world
    // for good, no tick left to end it, a grenade's with its fuse held.
    while ArraySize(this.m_copies) >= 32 {
      let oldest = this.m_copies[0];
      this.LetGo(oldest);
      this.HandBack(oldest);
      this.Spent(oldest, this.Now());
      ArrayErase(this.m_copies, 0);
    }
    ArrayPush(this.m_copies, copy);
  }

  // What a puppet's left hand held before a grenade's copy took it (a dual
  // wielding V's second pistol) leaves the puppet's inventory at its next
  // ask, as Rearm's own put away (TandemWeapons.Shed): its hands are given a
  // new one after the throw, and this one stayed for good, one per grenade.
  private func PutAway(copy: ref<TandemThrowCopy>, held: ref<ItemObject>) -> Void {
    let system = this.System();
    if IsDefined(held) && (copy.flags & TandemThrows.ByNpcFlag()) == 0 && IsDefined(system) {
      system.PutAway(copy.player, held.GetItemID());
    }
  }

  // A grenade given to a puppet's left hand for a copy that goes without
  // flying (not launched in 1.5 s: its spawn slow; or making room): the
  // hands are checked against its player's again (TandemSystem
  // .RecheckArms), as after a throw, or the grenade stayed in that hand,
  // in place of what its player holds, until their next change of weapon.
  private func HandBack(copy: ref<TandemThrowCopy>) -> Void {
    if !copy.given || copy.launched || (copy.flags & TandemThrows.ByNpcFlag()) != 0 {
      return;
    }
    let system = this.System();
    if IsDefined(system) {
      system.RecheckArms(copy.player);
    }
  }

  // The newest copy of that player's number: a thrower's game numbers its
  // throws from 1 again once its world is built again (a save loaded, a
  // game back from a crash), while a copy of its old world's (a stuck knife,
  // 2 min) may still wait here under the same number.
  private func CopyOf(player: Uint32, id: Uint32) -> ref<TandemThrowCopy> {
    let i = ArraySize(this.m_copies) - 1;
    while i >= 0 {
      let copy = this.m_copies[i];
      if copy.player == player && copy.id == id {
        return copy;
      }
      i -= 1;
    }
    return null;
  }

  public func Ended(event: TandemFightEvent) -> Void {
    let copy = this.CopyOf(event.player, event.id);
    if !IsDefined(copy) {
      return;
    }
    copy.ended = true;
    copy.endHow = event.level;
    copy.endAt = Vector4(event.x, event.y, event.z, 1.0);
    copy.endedAt = this.Now();
    if IsDefined(copy.object) {
      this.Finish(copy);
    }
  }

  // Where the real one is now (ThrowPath): a copy that strayed from it is
  // put on its path (TandemFight.PathFix: left alone within 1.5 m in flight,
  // 0.4 m lying still).
  public func OnPath(event: TandemFightEvent) -> Void {
    let copy = this.CopyOf(event.player, event.id);
    let grenade: wref<BaseGrenade> = null;
    if IsDefined(copy) {
      grenade = copy.object as BaseGrenade;
    }
    if !IsDefined(grenade) || copy.ended {
      return;
    }
    let at = Vector4(event.x, event.y, event.z, 1.0);
    let velocity = Vector4(event.dx, event.dy, event.dz, 0.0);
    let here = grenade.GetWorldPosition();
    let fix = TandemFight.PathFix(here, at, velocity);
    if fix != 0 {
      let record = TweakDBInterface.GetGrenadeRecord(copy.item);
      let gravity = IsDefined(record) && IsDefined(record.DeliveryMethod()) ? record.DeliveryMethod().AccelerationZ() : -9.8;
      grenade.TandemFollow(at, velocity, gravity, fix == 2);
      this.m_pathsFixed += 1;
      TandemNative.Log(s"throws: player \(copy.player)'s throw \(copy.id) was \(Vector4.Distance(here, at)) m off the real one's path: put on it (\(fix == 2 ? "flying on" : "lying still"))");
    }
  }

  // tools/game.sh cmd throws report
  public func Report() -> Void {
    TandemNative.Log(s"throws: ours in flight \(ArraySize(this.m_ours)), path samples said \(this.m_pathsSaid) (\(this.m_bouncesSaid) at a bounce); copies here \(ArraySize(this.m_copies)), put back on their real path \(this.m_pathsFixed); stale throws dropped \(TandemFight.StaleThrows())");
  }

  // The thrower's body here: a puppet, or (kThrowByNpc) the NPC's proxy.
  private func ThrowerOf(copy: ref<TandemThrowCopy>) -> ref<GameObject> {
    if (copy.flags & TandemThrows.ByNpcFlag()) != 0 {
      return this.TargetOf(copy.npc, 0u);
    }
    let system = this.System();
    return IsDefined(system) ? system.PuppetOf(copy.player) : null;
  }

  // Every frame of the session (TandemOutcomes.Tick).
  public func Tick() -> Void {
    let now = this.Now();
    this.Drain();
    this.Measure(now);
    this.SayPaths(now);
    let i = 0;
    while i < ArraySize(this.m_copies) {
      let copy = this.m_copies[i];
      let keep = true;
      if !copy.launched {
        if this.Launch(copy, now) {
          copy.launched = true;
          copy.launchedAt = now;
          // Its end came first (a short throw: the real one went off before
          // our item spawned): ended once its launch has set it up (below).
        } else if now - copy.since > 1.5 {
          TandemNative.Log(s"throws: player \(copy.player)'s throw \(copy.id) (\(TandemNames.Of(copy.item))) not shown: no thrower or item to throw it from");
          this.HandBack(copy);
          keep = false;
        }
      } else if !IsDefined(copy.object) {
        // Knives and rounds: their projectile reports in (Bind) within a
        // moment; one that never does was not spawned. A grenade is bound
        // at its launch: gone, it was destroyed before its end.
        if TandemThrows.FromHand(copy) {
          if !copy.ended {
            this.Once(n"grenadeGone", s"throws: player \(copy.player)'s \(copy.kind == TandemThrows.GrenadeKind() ? "grenade" : "knife") \(copy.id) launched, its copy gone before its end");
          } else if copy.endHow == 1 {
            // An NPC's knife lies 3 s (projectile.npc_throwable_knife_params
            // .lifetime), then releases itself, the real one as its copy:
            // its end here, its owner's word (2) finding no copy left
            // (combat-throw-npc-knife, 2026-12-20).
            TandemNative.LogDebug(s"throws: player \(copy.player)'s throw \(copy.id) ended here (2): released at its own time, \(now - copy.endedAt) s after it stuck");
          }
          keep = false;
        } else if now - copy.launchedAt > 2.0 {
          if !copy.bound {
            this.Once(n"unbound", s"throws: player \(copy.player)'s throw \(copy.id) launched, its copy never seen");
          } else if copy.ended && copy.endHow == 1 {
            // Stuck, kept for its owner's pickup, and gone before it: the
            // projectile pool destroys only what was released to it
            // (research engine/combat.md §13.246), so something released
            // it (combat-throw-knife on instance c, 2026-12-06: vanilla,
            // before the tick bound the copy; now refused from its set-up).
            TandemNative.Log(s"throws: player \(copy.player)'s throw \(copy.id): its stuck copy went before its owner's pickup, \(now - copy.endedAt) s after it stuck");
          }
          keep = false;
        }
      } else if copy.ended && copy.endHow == 1 {
        // Stuck: it lies where the real one lies until its owner picks
        // that up (its Gone end); no word in 2 min (its owner gone): it
        // goes quietly.
        if now - copy.endedAt > 120.0 {
          copy.endHow = 2;
          this.Finish(copy);
          keep = false;
        }
      } else if copy.ended {
        // Its end came before its launch event set the copy up (the real
        // one went off before ours flew: a short throw, or the end in the
        // frame of the launch): BaseGrenade.TandemEnd does nothing to an
        // object not set up yet, and the launch then held its fuse, so it
        // lay armed for good, never going off. Tried each frame, 3 s at most.
        keep = false;
        if !copy.finished {
          if !this.Finish(copy) {
            if now - copy.launchedAt < 3.0 {
              keep = true;
            } else {
              TandemNative.Log(s"throws: player \(copy.player)'s throw \(copy.id) ended before its copy flew, and its copy never did");
            }
          }
        }
      } else if now - copy.launchedAt > 15.0 {
        // No end came (its thrower gone): it goes quietly.
        this.Finish(copy, 2);
        keep = false;
      }
      if keep {
        i += 1;
      } else {
        this.Spent(copy, now);
        ArrayErase(this.m_copies, i);
      }
    }
    this.PutSpentAway(now);
  }

  // A grenade's copy is over: the grenade item its thrower was given for it
  // (LaunchGrenade's GiveItem, one a throw, the same id each time) stays in
  // its inventory once the copy left the hand (RemoveItemFromSlot with its
  // entity kept: the copy is that entity), one more a throw. Taken out 10 s
  // later (PutSpentAway), not now: the copy may still be exploding (Detonate
  // releases it after its blast) and the item is its entity's. An NPC's
  // proxy keeps its own record's grenades (its corpse's loot): only those
  // beyond what it held before the give go (`keep`).
  private func Spent(copy: ref<TandemThrowCopy>, now: Float) -> Void {
    if !TandemThrows.FromHand(copy) || !copy.given {
      return;
    }
    let thrower = this.ThrowerOf(copy);
    if !IsDefined(thrower) {
      return;
    }
    let spent = new TandemSpentGrenade();
    spent.thrower = thrower.GetEntityID();
    spent.item = copy.item;
    spent.id = copy.givenItem;
    spent.at = now + 10.0;
    // An NPC's proxy keeps what it had before: only the ones given for its
    // throws go (each throw left one more on its corpse to loot).
    spent.keep = (copy.flags & TandemThrows.ByNpcFlag()) != 0 ? copy.heldBefore : -1;
    ArrayPush(this.m_spent, spent);
  }

  // The grenades of each spent entry out of their thrower's inventory, when
  // nothing of that kind can still be its copy's: no copy of that thrower's
  // and that grenade is left (one given, waiting in the hand, flying or
  // lying with its fuse held: each stays in m_copies until it ended or its
  // object is gone), and neither hand holds one. A later copy's own entry
  // takes them out after it.
  private func PutSpentAway(now: Float) -> Void {
    if ArraySize(this.m_spent) == 0 {
      return;
    }
    let kept: array<ref<TandemSpentGrenade>>;
    for spent in this.m_spent {
      if now < spent.at {
        ArrayPush(kept, spent);
      } else {
        this.PutAwayGrenades(spent);
      }
    }
    this.m_spent = kept;
  }

  private func PutAwayGrenades(spent: ref<TandemSpentGrenade>) -> Void {
    let thrower = GameInstance.FindEntityByID(this.m_game, spent.thrower) as GameObject;
    if !IsDefined(thrower) {
      return;
    }
    for copy in this.m_copies {
      if TandemThrows.FromHand(copy) && copy.given && copy.givenItem == spent.id {
        let theirs = this.ThrowerOf(copy);
        if IsDefined(theirs) && theirs.GetEntityID() == spent.thrower {
          return;
        }
      }
    }
    let id = spent.id;
    if TandemWeapons.HeldItem(thrower, t"AttachmentSlots.WeaponLeft") == id || TandemWeapons.HeldItem(thrower, t"AttachmentSlots.WeaponRight") == id {
      return;
    }
    let transactions = GameInstance.GetTransactionSystem(this.m_game);
    let count = transactions.GetItemQuantity(thrower, id) - Max(spent.keep, 0);
    if count > 0 && transactions.RemoveItem(thrower, id, count) {
      TandemNative.LogDebug(s"throws: \(count) spent \(TandemNames.Of(spent.item)) out of a thrower's inventory");
    }
  }

  private func Launch(copy: ref<TandemThrowCopy>, now: Float) -> Bool {
    let thrower = this.ThrowerOf(copy);
    if !IsDefined(thrower) {
      return false;
    }
    if copy.kind == TandemThrows.GrenadeKind() {
      return this.LaunchGrenade(copy, thrower);
    }
    if TandemThrows.FromHand(copy) {
      return this.LaunchNpcKnife(copy, thrower);
    }
    let launcher = copy.kind == TandemThrows.LauncherKind();
    let item = launcher ? this.LauncherArm(copy, thrower) : GameInstance.GetTransactionSystem(this.m_game).GetItemInSlot(thrower, t"AttachmentSlots.WeaponRight");
    if !IsDefined(item) {
      return false;
    }
    let template = TweakDBInterface.GetCName(copy.item + t".projectileTemplateName", n"None");
    if !IsNameValid(template) {
      this.Once(n"template", s"throws: no projectile template for \(TandemNames.Of(copy.item)): its copies are not shown");
      return false;
    }
    let launch = new gameprojectileSpawnerLaunchEvent();
    launch.launchParams.logicalPositionProvider = TandemThrows.At(copy.origin);
    launch.launchParams.logicalOrientationProvider = TandemThrows.Towards(copy.velocity);
    launch.templateName = template;
    launch.appearance = n"None";
    launch.owner = thrower;
    launch.projectileParams.ignoreMountedVehicleCollision = true;
    let component = this.AimComponent(copy, item.GetWorldPosition(), copy.velocity);
    if IsDefined(component) {
      launch.projectileParams.trackedTargetComponent = component;
      launch.projectileParams.targetPosition = ProjectileTargetingHelper.GetTargetingComponentsWorldPosition(component);
    }
    item.QueueEvent(launch);
    return true;
  }

  // A launcher round leaves the arm in the left hand (V's: the arm drawn
  // into WeaponLeft, LeftHandCyberwareHelper.DetachProjectile), and the
  // round reads its every parameter from the round installed on the arm it
  // left, on its owner (engine/combat.md §13.195): the thrower's round is
  // put on the puppet's arm first. Null: not yet (no arm, the arm still
  // spawning, the round going on).
  private func LauncherArm(copy: ref<TandemThrowCopy>, thrower: ref<GameObject>) -> ref<ItemObject> {
    let transactions = GameInstance.GetTransactionSystem(this.m_game);
    let slot = t"AttachmentSlots.WeaponLeft";
    let arm = transactions.GetItemInSlot(thrower, slot);
    if !IsDefined(arm) || transactions.IsSlotSpawningItem(thrower, slot, arm.GetItemID()) {
      return null;
    }
    if TandemThrows.InstalledRound(thrower, arm.GetItemID()) == copy.item {
      this.Once(StringToName(s"round \(TandemNames.Of(copy.item))"), s"throws: player \(copy.player)'s round (\(TandemNames.Of(copy.item))) leaves their puppet's arm, that round installed on it");
      return arm;
    }
    if !copy.fitted {
      copy.fitted = true;
      let round = TandemWeapons.ItemOf(thrower, copy.item);
      if !ItemID.IsValid(round) {
        round = ItemID.FromTDBID(copy.item);
        transactions.GiveItem(thrower, round, 1);
      }
      // What ItemModificationSystem.InstallItemPart does (final.reds 83581).
      if transactions.ForcePartInSlot(thrower, arm.GetItemID(), round, t"AttachmentSlots.ProjectileLauncherRound") {
        this.Once(StringToName(s"fitted \(TandemNames.Of(copy.item))"), s"throws: \(TandemNames.Of(copy.item)) installed on player \(copy.player)'s puppet's arm");
      } else {
        this.Once(n"notFitted", s"throws: \(TandemNames.Of(copy.item)) refused by player \(copy.player)'s puppet's arm (\(TandemNames.Of(ItemID.GetTDBID(arm.GetItemID()))))");
      }
    }
    return null;
  }

  // The round installed on a launcher arm (ProjectileLauncherRound
  // .SetCurrentlyInstalledRound's way); none: TDBID.None().
  public static func InstalledRound(owner: ref<GameObject>, arm: ItemID) -> TweakDBID {
    let installed = TDBID.None();
    let slots = ItemModificationSystem.GetAllSlots(owner, arm);
    for part in slots {
      if Equals(part.status, ESlotState.Taken) && part.slotID == t"AttachmentSlots.ProjectileLauncherRound" {
        installed = ItemID.GetTDBID(part.installedPart);
      }
    }
    return installed;
  }

  // A grenade's copy of this player's is still to leave their puppet's left
  // hand, where LaunchGrenade puts it first (TandemSystem.Rearm waits).
  public func HoldsLeftHand(player: Uint32) -> Bool {
    for copy in this.m_copies {
      if copy.player == player && !copy.launched && copy.kind == TandemThrows.GrenadeKind() && (copy.flags & TandemThrows.ByNpcFlag()) == 0 {
        return true;
      }
    }
    return false;
  }

  // The flags of the copy a puppet's projectile is about to be bound to
  // (Bind's choice); -1: none.
  public func PendingFlags(thrower: wref<GameObject>) -> Int32 {
    let player = TandemCombat.PuppetPlayer(this.m_game, thrower);
    if player == 0u {
      return -1;
    }
    for copy in this.m_copies {
      if copy.launched && !IsDefined(copy.object) && copy.kind != TandemThrows.GrenadeKind() && copy.player == player {
        return copy.flags;
      }
    }
    return -1;
  }

  // A grenade: the AI's own way of throwing one (AISubActionThrowItem
  // .ThrowItem): the item in the thrower's left hand, launched from there
  // with the thrower's arc.
  private func LaunchGrenade(copy: ref<TandemThrowCopy>, thrower: ref<GameObject>) -> Bool {
    let transactions = GameInstance.GetTransactionSystem(this.m_game);
    let slot = t"AttachmentSlots.WeaponLeft";
    let held = this.InHand(copy, thrower);
    if !IsDefined(held) {
      return false;
    }
    let grenade = held as BaseGrenade;
    if !IsDefined(grenade) {
      this.Once(n"notGrenade", s"throws: \(TandemNames.Of(copy.item)) is not a grenade here");
      return false;
    }
    let record = TweakDBInterface.GetGrenadeRecord(copy.item);
    let gravity = IsDefined(record) && IsDefined(record.DeliveryMethod()) ? record.DeliveryMethod().AccelerationZ() : -9.8;
    let launch = new gameprojectileSetUpAndLaunchEvent();
    launch.launchParams.launchMode = gameprojectileELaunchMode.FromLogic;
    launch.launchParams.logicalPositionProvider = TandemThrows.At(copy.origin);
    launch.launchParams.logicalOrientationProvider = TandemThrows.Towards(copy.velocity);
    launch.launchParams.visualPositionProvider = TandemThrows.At(copy.origin);
    launch.launchParams.visualOrientationProvider = TandemThrows.Towards(copy.velocity);
    launch.lerpMultiplier = 15.0;
    launch.owner = thrower;
    launch.trajectoryParams = ParabolicTrajectoryParams.GetAccelVelParabolicParams(Vector4(0.0, 0.0, gravity, 0.0), Vector4.Length(copy.velocity));
    let component = this.AimComponent(copy, copy.origin, copy.velocity);
    if IsDefined(component) {
      launch.projectileParams.trackedTargetComponent = component;
      launch.projectileParams.targetPosition = ProjectileTargetingHelper.GetTargetingComponentsWorldPosition(component);
    }
    // A copy before it flies: its OnShoot holds its fuse (HoldsFuse).
    this.Adopt(copy, grenade);
    grenade.QueueEvent(launch);
    transactions.RemoveItemFromSlot(thrower, slot, false);
    // The grenade took the place of what the left hand held (a dual
    // wielding V's second pistol): a puppet's hands are checked against
    // its player's again, or that pistol stayed gone until their next
    // change of weapon.
    let system = this.System();
    if (copy.flags & TandemThrows.ByNpcFlag()) == 0 && IsDefined(system) {
      system.RecheckArms(copy.player);
    }
    // Once per kind of grenade: combat-throw-kinds throws eight in a row.
    this.Once(StringToName(s"grenade \(TandemNames.Of(copy.item))"), s"throws: player \(copy.player)'s grenade \(copy.id) (\(TandemNames.Of(copy.item))) launched from \((copy.flags & TandemThrows.ByNpcFlag()) != 0 ? "its proxy" : "their puppet") at \(Vector4.Length(copy.velocity)) m/s");
    return true;
  }

  // The copy's item in the thrower's left hand, its spawn done; null until
  // then (given at the first ask).
  private func InHand(copy: ref<TandemThrowCopy>, thrower: ref<GameObject>) -> ref<ItemObject> {
    let transactions = GameInstance.GetTransactionSystem(this.m_game);
    let slot = t"AttachmentSlots.WeaponLeft";
    let held = transactions.GetItemInSlot(thrower, slot);
    if !IsDefined(held) || ItemID.GetTDBID(held.GetItemID()) != copy.item {
      if !copy.given {
        copy.given = true;
        this.PutAway(copy, held);
        transactions.RemoveItemFromSlot(thrower, slot);
        let id = ItemID.FromTDBID(copy.item);
        copy.heldBefore = transactions.GetItemQuantity(thrower, id);
        copy.givenItem = id;
        transactions.GiveItem(thrower, id, 1);
        transactions.AddItemToSlot(thrower, slot, id);
      }
      return null;
    }
    // In the slot but still spawning (its entity is there before the slot's
    // spawn is done): RemoveItemFromSlot destroys it then, whatever its
    // shouldDestroyEntity says (engine/presence.md §13.97). Launched once
    // it is done, a frame or a few later.
    if transactions.IsSlotSpawningItem(thrower, slot, held.GetItemID()) {
      return null;
    }
    return held;
  }

  // An NPC's thrown knife: the item from the proxy's left hand, as the AI
  // throws it (AISubActionThrowItem.ThrowItem), along the real one's
  // course (its measured launch, the record's fall), never caught by a V
  // here: whom the real one hit is its owner's to say (PlayerHit), and
  // the copy hitting our V would play the knife's hit on it
  // (ThrowableKnifeNPC.OnCollision) for a throw that may have missed.
  private func LaunchNpcKnife(copy: ref<TandemThrowCopy>, thrower: ref<GameObject>) -> Bool {
    let held = this.InHand(copy, thrower);
    if !IsDefined(held) {
      return false;
    }
    let knife = held as ThrowableKnifeNPC;
    if !IsDefined(knife) {
      this.Once(n"notKnife", s"throws: \(TandemNames.Of(copy.item)) is not an NPC's throwing knife here");
      return false;
    }
    let record = TweakDBInterface.GetGrenadeRecord(copy.item);
    let gravity = IsDefined(record) && IsDefined(record.DeliveryMethod()) ? record.DeliveryMethod().AccelerationZ() : 0.0;
    let launch = new gameprojectileSetUpAndLaunchEvent();
    launch.launchParams.launchMode = gameprojectileELaunchMode.FromLogic;
    launch.launchParams.logicalPositionProvider = TandemThrows.At(copy.origin);
    launch.launchParams.logicalOrientationProvider = TandemThrows.Towards(copy.velocity);
    launch.launchParams.visualPositionProvider = TandemThrows.At(copy.origin);
    launch.launchParams.visualOrientationProvider = TandemThrows.Towards(copy.velocity);
    launch.lerpMultiplier = 15.0;
    launch.owner = thrower;
    launch.trajectoryParams = ParabolicTrajectoryParams.GetAccelVelParabolicParams(Vector4(0.0, 0.0, gravity, 0.0), Vector4.Length(copy.velocity));
    let params = launch.projectileParams;
    let player = GetPlayer(this.m_game);
    if IsDefined(player) {
      gameprojectileWeaponParams.AddObjectToIgnoreCollisionWith(params, player.GetEntityID());
    }
    let system = this.System();
    if IsDefined(system) {
      for other in system.PuppetPlayers() {
        let puppet = system.PuppetOf(other);
        if IsDefined(puppet) {
          gameprojectileWeaponParams.AddObjectToIgnoreCollisionWith(params, puppet.GetEntityID());
        }
      }
    }
    launch.projectileParams = params;
    this.Adopt(copy, knife);
    knife.QueueEvent(launch);
    GameInstance.GetTransactionSystem(this.m_game).RemoveItemFromSlot(thrower, t"AttachmentSlots.WeaponLeft", false);
    this.Once(StringToName(s"knife \(TandemNames.Of(copy.item))"), s"throws: npc \(copy.npc)'s knife \(copy.id) (\(TandemNames.Of(copy.item))) launched from its proxy at \(Vector4.Length(copy.velocity)) m/s");
    return true;
  }

  // Homing: the part of what the copy flies at here that it aims for.
  private func AimComponent(copy: ref<TandemThrowCopy>, from: Vector4, forward: Vector4) -> wref<TargetingComponent> {
    let target = this.TargetOf((copy.flags & TandemThrows.ByNpcFlag()) != 0 ? 0u : copy.npc, copy.at);
    if !IsDefined(target) {
      return null;
    }
    return GameInstance.GetTargetingSystem(this.m_game).GetBestComponentOnTargetObject(from, Vector4.Normalize(forward), target, TargetComponentFilterType.Shooting);
  }

  // A smart round: the thrower's puppet's weapon fires a guided one at the
  // target, as an NPC's smart gun does (AIWeapon.Fire, shouldTrackTarget).
  private func FireSmart(copy: ref<TandemThrowCopy>) -> Void {
    let system = this.System();
    let puppet = IsDefined(system) ? system.PuppetOf(copy.player) : null;
    let target = this.TargetOf(copy.npc, copy.at);
    if !IsDefined(puppet) || !IsDefined(target) {
      this.Once(n"smartNoTarget", s"throws: player \(copy.player)'s smart round not fired: \(IsDefined(puppet) ? "its target is not here" : "no puppet")");
      return;
    }
    // From the hand that fired it (a dual wielding V's left: its flag).
    let left = (copy.flags & TandemThrows.LeftHandFlag()) != 0;
    let weapon = GameInstance.GetTransactionSystem(this.m_game).GetItemInSlot(puppet, left ? t"AttachmentSlots.WeaponLeft" : t"AttachmentSlots.WeaponRight") as WeaponObject;
    if !IsDefined(weapon) {
      this.Once(n"smartNoWeapon", s"throws: player \(copy.player)'s smart round not fired: its puppet holds no weapon\(left ? " in its left hand" : "")");
      return;
    }
    if left {
      this.Once(n"smartFromLeft", s"throws: player \(copy.player)'s smart round fired from its puppet's left weapon");
    }
    let component = GameInstance.GetTargetingSystem(this.m_game).GetBestComponentOnTargetObject(weapon.GetWorldPosition(), weapon.GetWorldForward(), target, TargetComponentFilterType.Shooting);
    if !IsDefined(component) {
      return;
    }
    let params: gameprojectileWeaponParams;
    params.smartGunAccuracy = 1.0;
    params.smartGunIsProjectileGuided = true;
    params.trackedTargetComponent = component;
    params.targetPosition = ProjectileTargetingHelper.GetTargetingComponentsWorldPosition(component);
    // Ours to see, never to catch: our V is not in its way.
    let player = GetPlayer(this.m_game);
    if IsDefined(player) && target != player {
      gameprojectileWeaponParams.AddObjectToIgnoreCollisionWith(params, player.GetEntityID());
    }
    weapon.AI_ShootAt(IPositionProvider.CreatePlacedComponentPositionProvider(component), target, puppet, Cast<Uint16>(0), params, Cast<Uint8>(1), 0.0);
    this.Once(n"smartCopy", s"throws: player \(copy.player)'s smart round fired from their puppet at npc \(copy.npc) / player \(copy.at)");
  }

  // A projectile a puppet's (or proxy's) item spawned: the copy of that
  // thrower's oldest launched one still unbound.
  public func Bind(object: ref<ItemObject>, thrower: wref<GameObject>) -> Bool {
    let player = TandemCombat.PuppetPlayer(this.m_game, thrower);
    for copy in this.m_copies {
      if copy.launched && !IsDefined(copy.object) && copy.kind != TandemThrows.GrenadeKind() && copy.player == player && player != 0u {
        this.Adopt(copy, object);
        // Once per item: a knife, then an axe (combat-throw-knife).
        this.Once(StringToName(s"bound \(TandemNames.Of(copy.item))"), s"throws: player \(copy.player)'s throw \(copy.id) (kind \(copy.kind)) flies here");
        if copy.ended {
          this.Finish(copy);
        }
        return true;
      }
    }
    return false;
  }

  private func Adopt(copy: ref<TandemThrowCopy>, object: ref<ItemObject>) -> Void {
    copy.object = object;
    copy.bound = true;
    while ArraySize(this.m_copyIds) >= 64 {
      ArrayErase(this.m_copyIds, 0);
    }
    ArrayPush(this.m_copyIds, object.GetEntityID());
  }

  // The real one's end, on its copy. False: not played (no copy, or one its
  // launch has not set up yet).
  private func Finish(copy: ref<TandemThrowCopy>, opt how: Int32) -> Bool {
    let object = copy.object;
    if !IsDefined(object) {
      return false;
    }
    let end = copy.ended ? copy.endHow : how;
    let at = copy.ended ? copy.endAt : object.GetWorldPosition();
    let grenade = object as BaseGrenade;
    let knife = object as MeleeProjectile;
    let npcKnife = object as ThrowableKnifeNPC;
    let round = object as ProjectileLauncherRound;
    let played = true;
    if IsDefined(grenade) {
      played = grenade.TandemEnd(end, at);
    } else if IsDefined(knife) {
      knife.TandemEnd(end, at);
    } else if IsDefined(npcKnife) {
      npcKnife.TandemEnd(end, at);
    } else if IsDefined(round) {
      // Bound once its shot ran (set up): one not alive ended on its own.
      round.TandemEnd(end, at);
    }
    if !played {
      return false;
    }
    copy.finished = true;
    // Each one (debug): said once per game run, a second scenario's throw
    // was never heard (combat-throw-host after another, 2026-11-22).
    TandemNative.LogDebug(s"throws: player \(copy.player)'s throw \(copy.id) ended here (\(end))");
    return true;
  }

  // A grenade copy's own fuse waits for the real one's end.
  public func HoldsFuse(grenade: ref<BaseGrenade>) -> Bool {
    return this.IsCopy(grenade);
  }

  public static func At(position: Vector4) -> ref<IPositionProvider> {
    let world: WorldPosition; // assigned on every path: filled whole by SetVector4
    WorldPosition.SetVector4(world, position);
    return IPositionProvider.CreateStaticPositionProvider(world);
  }

  public static func Towards(velocity: Vector4) -> ref<IOrientationProvider> {
    let way = Vector4.Length(velocity) > 0.01 ? Vector4.Normalize(velocity) : Vector4(0.0, 1.0, 0.0, 0.0);
    return IOrientationProvider.CreateStaticOrientationProvider(Quaternion.BuildFromDirectionVector(way));
  }

  // A knife's or a round's projectile left its item (its hook, any thread):
  // queued with the record the others spawn it from (the knife, with its
  // projectile template; the launcher's round) for Drain, which tells ours
  // from a puppet's copy to bind.
  public static func OnProjectileShot(object: ref<ItemObject>, eventData: ref<gameprojectileShootEvent>, kind: Int32) -> Void {
    let throws = TandemThrows.Of(object.GetGame());
    if !IsDefined(throws) {
      return;
    }
    let item = TDBID.None();
    let flags = 0;
    let round = object as ProjectileLauncherRound;
    if IsDefined(round) {
      item = round.TandemInstalledRound();
      flags = round.TandemActionFlags();
    } else {
      let weapon = eventData.weapon as ItemObject;
      if IsDefined(weapon) {
        item = ItemID.GetTDBID(weapon.GetItemID());
      }
    }
    TandemThrows.QueueShot(object, eventData, kind, flags, item);
  }

  // A player left (TandemSystem.HandleEvents): the ends of their throws
  // never come, so their copies go at once, not at the 15 s or 2 min wait.
  // Left to itself in flight, a copy runs its own game logic without its
  // thrower: a cutting grenade's (homing) ended it 8.6 s in, "gone before
  // its end" (combat-throw-kinds on instance c, 2026-12-07: the guest left
  // with its second grenade in the air).
  public func Left(player: Uint32) -> Void {
    let i = 0;
    while i < ArraySize(this.m_copies) {
      let copy = this.m_copies[i];
      if copy.player == player {
        this.LetGo(copy);
        ArrayErase(this.m_copies, i);
      } else {
        i += 1;
      }
    }
  }

  // A copy still here (in flight with its fuse held, or stuck) whose
  // owner's word no longer comes: it goes quietly.
  private func LetGo(copy: ref<TandemThrowCopy>) -> Void {
    if !IsDefined(copy.object) {
      return;
    }
    if !copy.ended {
      this.Finish(copy, 2);
    } else if copy.endHow == 1 {
      copy.endHow = 2;
      this.Finish(copy);
    }
  }

  // test reset: each once-only line may be said again.
  public func ResayForTests() -> Void {
    ArrayClear(this.m_logged);
  }

  public func End() -> Void {
    // What the hooks queued in the session's last frame: no session to say
    // it in.
    TandemStreaming.TakeObjects(TandemObjectKind.Throw());
    // A copy still here waits for its owner's word, which no longer comes:
    // it goes with the session.
    for copy in this.m_copies {
      this.LetGo(copy);
    }
    ArrayClear(this.m_ours);
    ArrayClear(this.m_ourIds);
    ArrayClear(this.m_ourStuck);
    ArrayClear(this.m_ourTracks);
    ArrayClear(this.m_measuring);
    ArrayClear(this.m_measuringObject);
    ArrayClear(this.m_copies);
    ArrayClear(this.m_copyIds);
    ArrayClear(this.m_spent);
    ArrayClear(this.m_logged);
  }
}

// ---- the objects' own scripts: what each says and how a copy ends ----

// A grenade leaves a hand (OnShootTarget calls this too), on whatever
// thread: a copy's fuse is held at once; the rest (ours, our NPC's, the
// host's) is queued for the tick (TandemThrows.Drain).
@wrapMethod(BaseGrenade)
protected cb func OnShoot(eventData: ref<gameprojectileShootEvent>) -> Bool {
  let result = wrappedMethod(eventData);
  let throws = TandemThrows.Of(this.GetGame());
  if !IsDefined(throws) {
    return result;
  }
  if throws.HoldsFuse(this) {
    // It explodes when and where the real one did (ThrowEnd).
    this.m_detonationTimerActive = false;
    return result;
  }
  let flags = 0;
  if Equals(this.GetDeliveryMethod(), gamedataGrenadeDeliveryMethodType.Sticky) {
    flags += TandemThrows.StickyFlag();
  }
  if Equals(this.GetDeliveryMethod(), gamedataGrenadeDeliveryMethodType.Homing) {
    flags += TandemThrows.HomingFlag();
  }
  TandemThrows.QueueShot(this, eventData, TandemThrows.GrenadeKind(), flags, ItemID.GetTDBID(this.GetItemID()));
  return result;
}

// A grenade bounced, on whatever thread: its place and moment queued, our
// own said on the tick (TandemThrows.TakeBounces) as an extra path sample.
@wrapMethod(BaseGrenade)
protected cb func OnCollision(eventData: ref<gameprojectileHitEvent>) -> Bool {
  let result = wrappedMethod(eventData);
  if TandemNative.IsStarted() && TandemNative.You() != 0u && IsDefined(eventData) && ArraySize(eventData.hitInstances) > 0 && this.m_isAlive {
    let user = this.GetUser();
    if IsDefined(user) && user.IsPlayer() {
      let hit = eventData.hitInstances[0];
      let at = Vector4.IsZero(hit.projectilePosition) ? hit.position : hit.projectilePosition;
      let time = Cast<Int32>(EngineTime.ToFloat(GameInstance.GetEngineTime(this.GetGame())) * 1000.0);
      TandemStreaming.QueuePoint(TandemPointKind.ThrowBounce(), this.GetEntityID(), EntityID.FromHash(0ul), n"None", at, time);
    }
  }
  return result;
}

// A grenade's end, on whatever thread: queued; the tick says it when the
// grenade is one of ours (TandemThrows.Drain).
@wrapMethod(BaseGrenade)
protected func Detonate(opt hitNormal: Vector4) {
  if IsDefined(TandemThrows.Of(this.GetGame())) && !this.m_hasExploded {
    TandemThrows.QueueEnd(this, 0);
  }
  wrappedMethod(hitNormal);
}

@wrapMethod(BaseGrenade)
protected final func Release(opt isInstant: Bool) {
  if IsDefined(TandemThrows.Of(this.GetGame())) && this.m_isAlive {
    TandemThrows.QueueEnd(this, 2);
  }
  wrappedMethod(isInstant);
}

// A copy that strayed from the real one's path: put where the real one is,
// flying on from there the real one's way (a parabola of its speed, as it
// was launched: TandemThrows.LaunchGrenade), or lying still.
@addMethod(BaseGrenade)
public func TandemFollow(at: Vector4, velocity: Vector4, gravity: Float, flying: Bool) -> Void {
  if !this.m_isAlive {
    return;
  }
  let speed = Vector4.Length(velocity);
  let way = speed > 0.01 ? velocity / speed : this.GetWorldForward();
  let facing = Quaternion.BuildFromDirectionVector(way);
  this.m_projectileComponent.ClearTrajectories();
  GameInstance.GetTeleportationFacility(this.GetGame()).Teleport(this, at, Quaternion.ToEulerAngles(facing));
  if !flying {
    return;
  }
  // The trajectory starts from the component's desired transform
  // (ProjectileComponent.SetDesiredTransform, as a homing miss does).
  let from: Transform; // assigned on every path: position and orientation set below
  Transform.SetPosition(from, at);
  Transform.SetOrientation(from, facing);
  this.m_projectileComponent.SetDesiredTransform(from);
  this.m_projectileComponent.AddParabolic(ParabolicTrajectoryParams.GetAccelVelParabolicParams(Vector4(0.0, 0.0, gravity, 0.0), speed));
}

// A copy's end: where the real one ended, as it ended. False: not set up
// yet (its launch event not run: m_isAlive comes with its Reset).
@addMethod(BaseGrenade)
public func TandemEnd(how: Int32, at: Vector4) -> Bool {
  if !this.m_isAlive {
    return false;
  }
  this.m_projectileComponent.ClearTrajectories();
  GameInstance.GetTeleportationFacility(this.GetGame()).Teleport(this, at, EulerAngles());
  if how == 0 {
    this.Detonate(this.lastHitNormal);
  } else if how == 2 {
    this.Release(true);
  }
  return true;
}

// A copy of another V's blade is known from its set-up (its owner a
// puppet), before any of vanilla's ways of taking it can ask: its weapon's
// ThrowRecovery listener, registered right here; a pickup on touch; its
// lifetime. The tick binds the copy (TandemThrows.Bind) a frame after its
// shot, too late for a release asked in between: on instance c
// (combat-throw-knife, 2026-12-06) the copy went back to the projectile pool
// unbound and the pool destroyed it (research engine/combat.md §13.246).
// The projectile is pooled: a reused one starts over (its owner may be our
// V now).
@addField(MeleeProjectile)
public let m_tandemCopy: Bool;

@wrapMethod(MeleeProjectile)
protected cb func OnProjectileInitialize(eventData: ref<gameprojectileSetUpEvent>) -> Bool {
  this.m_tandemCopy = TandemCombat.PuppetPlayer(this.GetGame(), eventData.owner) != 0u;
  this.m_tandemRelease = false;
  return wrappedMethod(eventData);
}

// A thrown knife or axe leaves the hand, straight or at a target (queued:
// TandemThrows.OnProjectileShot).
@wrapMethod(MeleeProjectile)
protected cb func OnShoot(eventData: ref<gameprojectileShootEvent>) -> Bool {
  let result = wrappedMethod(eventData);
  TandemThrows.OnProjectileShot(this, eventData, TandemThrows.KnifeKind());
  return result;
}

@wrapMethod(MeleeProjectile)
protected cb func OnShootTarget(eventData: ref<gameprojectileShootTargetEvent>) -> Bool {
  let result = wrappedMethod(eventData);
  TandemThrows.OnProjectileShot(this, eventData, TandemThrows.KnifeKind());
  return result;
}

// Stuck in a wall or a body: said once, where (queued: the tick says ours).
// A copy's prompt goes at once.
@wrapMethod(MeleeProjectile)
protected cb func OnCollision(eventData: ref<gameprojectileHitEvent>) -> Bool {
  let result = wrappedMethod(eventData);
  if IsDefined(TandemThrows.Of(this.GetGame())) {
    if this.m_tandemCopy {
      // Not ours to pick up: no prompt.
      let off = new InteractionSetEnableEvent();
      off.enable = false;
      this.QueueEvent(off);
    } else {
      TandemThrows.QueueEnd(this, 1);
    }
  }
  return result;
}

// The owner picks it up (or its time is up): the copies go. A copy goes at
// its owner's word alone (TandemEnd 2, TandemFight.BladeGoes): vanilla
// releases it when the puppet's weapon's ThrowRecovery pool fills, and the
// owner's pickup found nothing to take away (combat-throw-knife,
// 2026-11-29).
@addField(MeleeProjectile)
public let m_tandemRelease: Bool;

@wrapMethod(MeleeProjectile)
public final func TryToReleaseProjectile() {
  if !TandemFight.BladeGoes(this.m_tandemCopy, this.m_tandemRelease) {
    return;
  }
  // Ours gone (queued: the tick says it, TandemThrows.Drain).
  if !this.m_tandemCopy && !this.m_wasPicked && IsDefined(TandemThrows.Of(this.GetGame())) {
    TandemThrows.QueueEnd(this, 2);
  }
  wrappedMethod();
}

// A copy is never picked up: the real one is its owner's, in their world.
@wrapMethod(MeleeProjectile)
protected cb func OnInteractionActivationEvent(evt: ref<InteractionActivationEvent>) -> Bool {
  if !TandemFight.BladeGoes(this.m_tandemCopy, false) {
    return false;
  }
  return wrappedMethod(evt);
}

@addMethod(MeleeProjectile)
public func TandemEnd(how: Int32, at: Vector4) -> Void {
  if how == 2 {
    this.m_tandemRelease = true;
    this.TryToReleaseProjectile();
    return;
  }
  this.m_projectileComponent.ClearTrajectories();
  GameInstance.GetTeleportationFacility(this.GetGame()).Teleport(this, at, EulerAngles());
}

// An NPC's thrown knife leaves its hand (OnShootTarget calls OnShoot), on
// whatever thread: queued for the tick (TandemThrows.Drain: ours to say
// when it is our NPC's).
@wrapMethod(ThrowableKnifeNPC)
protected cb func OnShoot(eventData: ref<gameprojectileShootEvent>) -> Bool {
  let result = wrappedMethod(eventData);
  if IsDefined(TandemThrows.Of(this.GetGame())) {
    TandemThrows.QueueShot(this, eventData, TandemThrows.KnifeKind(), 0, ItemID.GetTDBID(this.GetItemID()));
  }
  return result;
}

// It stopped: stuck where it hit (said once: TandemThrows.OnOurEnd), or in
// a V, where vanilla hides it (a player) and the copies go (a V's body is
// not where it is on another game). Queued: the tick says our NPC's.
@wrapMethod(ThrowableKnifeNPC)
protected cb func OnCollision(eventData: ref<gameprojectileHitEvent>) -> Bool {
  let wasStopped = this.m_projectileStopped;
  let result = wrappedMethod(eventData);
  if !wasStopped && this.m_projectileStopped && IsDefined(TandemThrows.Of(this.GetGame())) && IsDefined(eventData) && ArraySize(eventData.hitInstances) > 0 {
    let first = eventData.hitInstances[0];
    let hit = this.GetObject(first);
    let inAV = IsDefined(hit) && (hit.IsPlayer() || TandemCombat.PuppetPlayer(this.GetGame(), hit) != 0u);
    TandemThrows.QueueEnd(this, inAV ? 2 : 1);
  }
  return result;
}

// Its time is up (or a copy's end): released. Queued as its end.
@wrapMethod(ThrowableKnifeNPC)
protected final func ReleaseKnife() -> Void {
  if IsDefined(TandemThrows.Of(this.GetGame())) {
    TandemThrows.QueueEnd(this, 2);
  }
  wrappedMethod();
}

@addMethod(ThrowableKnifeNPC)
public func TandemEnd(how: Int32, at: Vector4) -> Void {
  if how == 2 {
    this.ReleaseKnife();
    return;
  }
  this.m_projectileComponent.ClearTrajectories();
  GameInstance.GetTeleportationFacility(this.GetGame()).Teleport(this, at, EulerAngles());
}

// An arm launcher round, straight or tracking. A puppet's copy takes the
// thrower's action first (TandemCopyAction).
@wrapMethod(ProjectileLauncherRound)
protected cb func OnShoot(eventData: ref<gameprojectileShootEvent>) -> Bool {
  this.TandemCopyAction(eventData.owner);
  let result = wrappedMethod(eventData);
  TandemThrows.OnProjectileShot(this, eventData, TandemThrows.LauncherKind());
  return result;
}

@wrapMethod(ProjectileLauncherRound)
protected cb func OnShootTarget(eventData: ref<gameprojectileShootTargetEvent>) -> Bool {
  this.TandemCopyAction(eventData.owner);
  let result = wrappedMethod(eventData);
  TandemThrows.OnProjectileShot(this, eventData, TandemThrows.LauncherKind());
  return result;
}

// A round's end, on whatever thread: queued; the tick says it when the
// round is one of ours (TandemThrows.Drain).
@wrapMethod(ProjectileLauncherRound)
protected final func ExecuteGameEffect(projectilePosition: Vector4) {
  if IsDefined(TandemThrows.Of(this.GetGame())) {
    TandemThrows.QueueEnd(this, 0);
  }
  wrappedMethod(projectilePosition);
}

@wrapMethod(ProjectileLauncherRound)
protected final func Release() {
  if IsDefined(TandemThrows.Of(this.GetGame())) && this.m_isAlive {
    TandemThrows.QueueEnd(this, 2);
  }
  wrappedMethod();
}

@addMethod(ProjectileLauncherRound)
public func TandemEnd(how: Int32, at: Vector4) -> Void {
  if !this.m_isAlive {
    return;
  }
  if how == 0 {
    this.ExecuteGameEffect(at);
  }
  this.Release();
}

@addMethod(ProjectileLauncherRound)
public func TandemInstalledRound() -> TweakDBID {
  return ItemID.GetTDBID(this.m_installedProjectile);
}

// Our round's action as the game read it (OnProjectileInitialize, from our
// V's PSM): proto::kThrowQuick, kThrowCharged, or 0.
@addMethod(ProjectileLauncherRound)
public func TandemActionFlags() -> Int32 {
  if Equals(this.m_actionType, ELauncherActionType.QuickAction) {
    return TandemThrows.QuickFlag();
  }
  if Equals(this.m_actionType, ELauncherActionType.ChargeAction) {
    return TandemThrows.ChargedFlag();
  }
  return 0;
}

// A copy's action is the thrower's: the game reads it from the local
// player's PSM (SetProjectileLauncherAction), which on this game is not the
// thrower's (speed -1, no attack record: engine/combat.md §13.195). Set
// before its OnShoot reads it (its launch mode, attack, speed), and its
// collision again (SetCollisionAction read it at its set-up). Only this
// round's own fields change.
@addMethod(ProjectileLauncherRound)
public func TandemCopyAction(owner: wref<GameObject>) -> Void {
  let throws = TandemThrows.Of(this.GetGame());
  if !IsDefined(throws) {
    return;
  }
  let flags = throws.PendingFlags(owner);
  if flags < 0 {
    return;
  }
  if (flags & TandemThrows.QuickFlag()) != 0 {
    this.m_actionType = ELauncherActionType.QuickAction;
  } else if (flags & TandemThrows.ChargedFlag()) != 0 {
    this.m_actionType = ELauncherActionType.ChargeAction;
  } else {
    return;
  }
  this.SetCollisionAction();
}
