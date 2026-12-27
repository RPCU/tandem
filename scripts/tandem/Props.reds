// Physics props between players (docs/architecture/props.md; engine facts:
// docs/research/engine/devices.md §13.169).
//
// A placed prop with a physics body (a placed entity's PhysicalMeshComponent:
// a bin, a crate, a chair, a cone that is an entity; or, most of a street's
// clutter, a body of a world node, which has no entity: named by its node's
// pose, TandemObjects.NodeBody, research devices.md §13.212) that something
// moved is the area owner's, as its NPCs and its street are:
// - The game that runs the area round our V (TandemArea.Owns) simulates its
//   props as alone. A prop the engine tells touched (its entity's
//   PhysicalCollisionEvent, queued by the hook below on whatever thread)
//   within 100 m of our V (a world node's body: one the plugin finds
//   moving or woken, TandemObjects.NodeTouches) is followed while it moves: its body's place,
//   pose and speed ten times a second (TandemObjects.PropMoving, PropsRound),
//   then where it came to rest (PropRested: the session's record).
// - Another game's moving prop is held to that game's word: our instance's
//   body kinematic, put where the owner's states say, drawn 200 ms in the
//   past (TandemObjects.PropDrawn); at its rest, put there and given back to
//   our physics once physics has run, asleep where the owner's lies (Place).
// - A game that does not run its area never simulates a competing copy: a
//   touch on our instance (by our V, its car, or anything else here) is a push to the owner
//   (PropPushed: our instance moved at once, for feel; the owner gives its
//   real prop the same speed and its word puts ours right). Any touch of
//   ours the owner never answers within 2 s is put back where it stood
//   (degraded fallback "prop put back").
// - A prop the session's record has at rest elsewhere than where our world
//   put it (a late joiner, a prop moved before our V came) is put there
//   once its entity is in our world, checked once a second within 120 m.
//
// tools/game.sh cmd props (counts) | props look [HEX[/PART]] (that prop,
// else the one V looks at) | props push [M/S] [toward] [HEX[/PART]] (pushes
// it away from our V, or toward it, as our V's touch would) | props at HEX[/PART] (where a prop is here) | props
// parts HEX (each part of an entity, how it stands) | props find [M] (the
// physics props within M m of our V) | props breakables [M] (what a break
// could free a body of) | props nodes [M] (the world node bodies within M
// m of our V) | props break HEX/PART (a world node's instance, as a hard
// hit would); test query prop HEX[/PART] ("broken": a node's instance)
// (TestQuery.reds).

public class TandemPropMotion {
  public let entity: EntityID;
  public let part: Int32;
  public let body: ref<PhysicalBodyInterface>;
  public let last: Vector4;
  // Its orientation at the last read: its spin is read from it.
  public let lastTurn: Quaternion;
  public let still: Vector4;
  public let stillAt: Float;
  // Where it stood within 10 cm since `settleAt`, and when it was first
  // followed (props::FollowOf: settled, or followed too long).
  public let settle: Vector4;
  public let settleAt: Float;
  public let startAt: Float;
  // When it was read last, exact (TandemClock.RealSeconds): its velocity is
  // a step over it.
  public let readAt: Double;
  // Another V's push given it, no state of it told since: its pusher waits
  // for our word (a refusal if it goes first: props::AnswerPush).
  public let pusher: Uint32;
  public let waiting: Bool;
}

public class TandemPropHeld {
  public let entity: EntityID;
  public let part: Int32;
  public let owner: Uint32;
  public let body: ref<PhysicalBodyInterface>;
  // Its own kinematic state before the owner's word held it: what it is
  // given back (a body kinematic by design stays so).
  public let wasKinematic: Bool;
}

// A touch on our instance of a prop another game runs: where it stood, and
// whether our V's push was told (its speed read the tick after).
public class TandemPropKick {
  public let entity: EntityID;
  public let part: Int32;
  public let body: ref<PhysicalBodyInterface>;
  public let from: Transform;
  public let at: Float;
  // The same, exact: its push's speed is a step over it.
  public let atExact: Double;
  public let ours: Bool;
  public let told: Bool;
  public let toldAt: Float;
}

// Our put back of a prop another game runs, and when: what moves it soon
// after is its settling, not a touch (props::TouchAfterPutBack).
public class TandemPropPutBack {
  public let entity: EntityID;
  public let part: Int32;
  public let at: Float;
}

// (test) Where a prop the session moved first stood: the test reset puts
// it back, so the next scenario finds it where the last found it (a bin
// pushed by props-host was gone from props-guest's view, 2026-11-29).
public class TandemPropOrigin {
  public let entity: EntityID;
  public let part: Int32;
  public let from: Transform;
  public let kinematic: Bool;
}

// A body being put somewhere (a rest, a put back): kinematic there until
// physics has run (TandemPropSync.PlaceTime), then given back as it was.
// The engine queues a body's changes and runs them at its next physics
// step, a later one of a kind overwriting the first: kinematic on, put,
// kinematic off in one tick ran as kinematic off, then put, and the body
// stayed where it was (props-latecomer 2026-12-05: 2.03 m from the rest
// told).
public class TandemPropPlacing {
  public let entity: EntityID;
  public let part: Int32;
  public let body: ref<PhysicalBodyInterface>;
  public let wasKinematic: Bool;
  public let at: Float;
  // Logged once it is there.
  public let line: String;
}

public class TandemPropSync extends ScriptableSystem {
  private let m_you: Uint32;
  private let m_origins: array<ref<TandemPropOrigin>>;
  private let m_moving: array<ref<TandemPropMotion>>;
  private let m_held: array<ref<TandemPropHeld>>;
  private let m_kicks: array<ref<TandemPropKick>>;
  private let m_putBacks: array<ref<TandemPropPutBack>>;
  private let m_placing: array<ref<TandemPropPlacing>>;
  // World nodes held with their collisions on (Freeze), said once a node:
  // each of its pieces and each placement of one were a fallback of their
  // own (28 of one node in a car's run, wheels-guest 2026-12-21). The
  // latest 64, cleared when a session starts or ends (Update).
  private let m_collidingNodes: array<EntityID>;
  // Entities a break just fractured (ours or another game's, replayed
  // here), and when: their freed parts are looked for a second.
  private let m_brokenIds: array<EntityID>;
  private let m_brokenAt: array<Float>;
  // The parts of those followed already (once each: one at rest within the
  // second is not followed again).
  private let m_brokenParts: array<EntityID>;
  private let m_brokenPart: array<Int32>;
  // Entities another game told a piece of before our fracture freed it,
  // and since when (PartHere: it waits a while).
  private let m_waitIds: array<EntityID>;
  private let m_waitAt: array<Float>;
  // Entities the session broke that our world showed whole again, broken
  // again by us this session (once each: PartHere).
  private let m_rebrokeIds: array<EntityID>;
  // When each was broken again (m_rebrokeIds' order).
  private let m_rebrokeAt: array<Float>;
  // Entities whose pieces another game told, gone here (our break of them
  // long since): said once each.
  private let m_goneIds: array<EntityID>;
  private let m_roundAt: Float;
  private let m_checkAt: Float;
  private let m_logged: Int32;
  // Counts for `props`.
  private let m_touched: Int32;
  private let m_nodeTouched: Int32;
  private let m_followed: Int32;
  private let m_full: Int32;
  private let m_rested: Int32;
  // Of those, told at rest settled or followed too long (Quieten).
  private let m_settled: Int32;
  private let m_heldCount: Int32;
  private let m_placed: Int32;
  private let m_kicked: Int32;
  private let m_putBack: Int32;
  private let m_given: Int32;
  private let m_gone: Int32;

  public static func Get(game: GameInstance) -> ref<TandemPropSync> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemPropSync") as TandemPropSync;
  }

  // How far from our V a touched prop is followed (regions::kShare).
  public static func Range() -> Float { return 100.0; }
  // Ours followed at once, others' held at once, at most.
  public static func MaxMoving() -> Int32 { return 32; }
  // An entity's parts read at most (a part is a byte on the wire; a lamp
  // post's pole has room for 48 pieces, devices.md §13.222).
  public static func MostParts() -> Int32 { return 64; }
  // Under 1 cm in half a second: at rest (props::kRestMove, kRestUs).
  public static func RestMove() -> Float { return 0.01; }
  public static func RestTime() -> Float { return 0.5; }
  // Within 10 cm for 2 s: settled (props::kSettleMove, kSettleUs).
  public static func SettleMove() -> Float { return 0.1; }
  // Ten rounds a second (props::kStatesEveryUs).
  public static func RoundTime() -> Float { return 0.1; }
  // The record's rests within this of our V are checked once a second.
  public static func Reach() -> Float { return 120.0; }
  // A body put somewhere is held there this long (physics steps between).
  public static func PlaceTime() -> Float { return 0.1; }
  // A piece's wait for our fracture is timed anew this long after it began
  // (props::kFractureWaitUs is the wait).
  public static func WaitForgotten() -> Float { return 10.0; }
  // A push's speed when nobody says (props push).
  public static func PushSpeed() -> Float { return 4.0; }
  // A prop's nominal mass where its body's own velocity setter is missing.
  public static func Mass() -> Float { return 10.0; }
  // (test) How far round our V `props find` looks when nobody says.
  public static func FindRadius() -> Float { return 40.0; }
  // (test) The candidates `props find` names, at most.
  public static func FindShown() -> Int32 { return 16; }
  // (test) A body farther than this from its entity is in no physics world
  // (a lamp post's lamp lies 8.4 m from its entity's place).
  public static func FindPlaced() -> Float { return 20.0; }

  // Every tick in a session, after TandemObjectSync took the queue
  // (Objects.reds: TakeEvents routes props here).
  public static func Tick(game: GameInstance, you: Uint32, now: Float) -> Void {
    let sync = TandemPropSync.Get(game);
    if IsDefined(sync) {
      sync.Update(you, now);
    }
  }

  public func Update(you: Uint32, now: Float) -> Void {
    let touches = TandemStreaming.TakePoints(TandemPointKind.PropTouch());
    // In a session or not (a test reset's put back).
    this.Settle(now);
    if this.m_you != you {
      // A new session, or its end: what we held goes back to our physics.
      this.ReleaseAll();
      this.m_you = you;
      this.m_logged = 0;
      ArrayClear(this.m_rebrokeIds);
      ArrayClear(this.m_rebrokeAt);
      ArrayClear(this.m_goneIds);
      // Said once a node a session: a second session's are its own.
      ArrayClear(this.m_collidingNodes);
    }
    if you == 0u {
      return;
    }
    let game = this.GetGameInstance();
    let ours = GetPlayer(game);
    if !IsDefined(ours) {
      return;
    }
    let here = ours.GetWorldPosition();
    let owns = TandemArea.Owns();
    for point in touches {
      this.Touched(point, ours, here, owns, now);
    }
    for touch in TandemObjects.NodeTouches(here, TandemPropSync.Range()) {
      if touch.kind == 6 {
        this.NodeBroke(touch);
      } else {
        this.NodeTouched(touch, owns, now);
      }
    }
    this.FollowBroken(owns, now);
    for event in TandemObjects.TakeProps() {
      this.Heard(event, now);
    }
    this.Follow(here, now);
    this.Draw();
    this.Answer(now);
    if now - this.m_checkAt >= 1.0 || now < this.m_checkAt {
      this.m_checkAt = now;
      this.Check(here);
    }
  }

  // What another game said of a prop: its motion (held to it), its rest, a
  // push for ours to give, its refusal of our push.
  private func Heard(event: TandemPropEvent, now: Float) -> Void {
    if event.kind == 1 {
      this.Hold(event);
    } else if event.kind == 2 {
      this.Rest(event);
    } else if event.kind == 3 {
      this.Give(event);
    } else if event.kind >= 7 && event.kind <= 10 {
      this.Refused(event, now);
    }
  }

  // A line per prop is too many after a blast: the first forty.
  private func LogSome(text: String) -> Void {
    if this.m_logged < 40 {
      this.m_logged += 1;
      TandemNative.Log(text);
    } else {
      TandemNative.LogDebug(text);
    }
  }

  // ---- bodies ----

  // A prop's body: the part-th physical mesh of its entity; past its
  // meshes (an entity with none: from part 0), its colliders'
  // (ColliderComponent, the other component a script reaches a body by,
  // devices.md §13.169); past those, its destruction components' pieces
  // (the whole before the fracture, each piece after: a lamp post's pole
  // falls as such a piece, devices.md §13.222). Another game names only
  // pieces (PartStep).
  public static func Body(entity: ref<Entity>, part: Int32) -> ref<PhysicalBodyInterface> {
    if !IsDefined(entity) {
      return null;
    }
    let index = 0;
    for component in entity.GetComponents() {
      let mesh = component as PhysicalMeshComponent;
      if IsDefined(mesh) {
        if index == part {
          return mesh.CreatePhysicalBodyInterface();
        }
        index += 1;
      }
    }
    for component in entity.GetComponents() {
      let collider = component as ColliderComponent;
      if IsDefined(collider) {
        if index == part {
          return collider.CreatePhysicalBodyInterface();
        }
        index += 1;
      }
    }
    for component in entity.GetComponents() {
      let destruction = component as PhysicalDestructionComponent;
      if IsDefined(destruction) {
        let pieces = TandemObjects.Pieces(destruction);
        if part < index + pieces {
          return TandemObjects.PieceBody(destruction, part - index) as PhysicalBodyInterface;
        }
        index += pieces;
      }
    }
    return null;
  }

  // Whether part `part` of an entity is the same body here as in a game
  // that fractured it (props::PartHereOf): 0 a body here (a mesh, a
  // collider, a piece our fracture freed), 1 a piece of a fracture not
  // played here yet, 2 none here, 3 gone here (our break of it long since),
  // 4 the session's break, ours mended: to break again. A destruction
  // component still whole names no part: no game tells it (FollowBroken
  // follows pieces only). `since`: seconds since another game's first word
  // on it waited; `rebroke`: ours broke it again already.
  public static func PartStep(entity: ref<Entity>, part: Int32, since: Float, rebroke: Bool) -> Int32 {
    if !IsDefined(entity) {
      return 2;
    }
    let solid = 0;
    let pieces = 0;
    // The first destruction component not counted: 0 none, 1 whole, 2
    // fractured with no pieces freed.
    let next = 0;
    for component in entity.GetComponents() {
      if IsDefined(component as PhysicalMeshComponent) || IsDefined(component as ColliderComponent) {
        solid += 1;
      }
      let destruction = component as PhysicalDestructionComponent;
      if IsDefined(destruction) && next == 0 {
        // Fractured, its pieces freed (the engine frees them a frame or
        // more after the fracture: one actor yet is the whole; none once
        // they went).
        let fractured = destruction.IsFractured();
        let freed = fractured ? TandemObjects.Pieces(destruction) : 0;
        if freed > 1 {
          pieces += freed;
        } else {
          next = fractured ? 2 : 1;
        }
      }
    }
    return TandemObjects.PartHere(entity.GetEntityID(), part, solid, pieces, next, since, rebroke);
  }

  // Another game's word on part `part` of `id` (PartStep): an entity not
  // in our world (a world node's, or not streamed in) is BodyOf's to find
  // (0). A piece waiting for our fracture is timed from the first word on
  // its entity that waited (a wait older than WaitForgotten: a new one).
  // The session's break our world mended is played again here (Rebreak),
  // then waited for.
  private func PartHere(id: EntityID, part: Int32) -> Int32 {
    let entity = this.Find(id);
    if !IsDefined(entity) {
      return 0;
    }
    let now = this.Now();
    let i = ArrayFindFirst(this.m_waitIds, id);
    if i >= 0 && (now - this.m_waitAt[i] >= TandemPropSync.WaitForgotten() || now < this.m_waitAt[i]) {
      ArrayErase(this.m_waitIds, i);
      ArrayErase(this.m_waitAt, i);
      i = -1;
    }
    // Our break again took (fractured here since), or is older than a
    // wait (WaitForgotten): a mend after it is broken again too. Once a
    // session, a pole that came into our world whole a second time
    // (pair-crowd-crossings 2026-12-21, partner: broken again at 19:50:57,
    // whole again at 19:51:42) kept the host's pieces "no physical body of
    // that index here".
    let rebroke = ArrayFindFirst(this.m_rebrokeIds, id);
    if rebroke >= 0 && (TandemPropSync.Fractured(entity) || now - this.m_rebrokeAt[rebroke] >= TandemPropSync.WaitForgotten() || now < this.m_rebrokeAt[rebroke]) {
      ArrayErase(this.m_rebrokeIds, rebroke);
      ArrayErase(this.m_rebrokeAt, rebroke);
    }
    let step = TandemPropSync.PartStep(entity, part, i >= 0 ? now - this.m_waitAt[i] : 0.0, ArrayContains(this.m_rebrokeIds, id));
    if step == 4 {
      this.Rebreak(entity, now);
      step = 1;
    }
    if step == 1 && i < 0 {
      if ArraySize(this.m_waitIds) >= TandemPropSync.MaxMoving() {
        ArrayErase(this.m_waitIds, 0);
        ArrayErase(this.m_waitAt, 0);
      }
      ArrayPush(this.m_waitIds, id);
      ArrayPush(this.m_waitAt, now);
    }
    return step;
  }

  // Any of its destruction components fractured here.
  public static func Fractured(entity: ref<Entity>) -> Bool {
    for component in entity.GetComponents() {
      let destruction = component as PhysicalDestructionComponent;
      if IsDefined(destruction) && destruction.IsFractured() {
        return true;
      }
    }
    return false;
  }

  // A break the session knows, whose entity our world shows whole again
  // (streamed in again, a reload), while another game names its pieces:
  // ours breaks again the way a replay does (its own trigger; its echo not
  // told), once each time it came back whole (PartHere forgets the break
  // again once it took, or a wait after it).
  private func Rebreak(entity: ref<Entity>, now: Float) -> Void {
    let id = entity.GetEntityID();
    if ArraySize(this.m_rebrokeIds) >= TandemPropSync.MaxMoving() {
      ArrayErase(this.m_rebrokeIds, 0);
      ArrayErase(this.m_rebrokeAt, 0);
    }
    ArrayPush(this.m_rebrokeIds, id);
    ArrayPush(this.m_rebrokeAt, now);
    for component in entity.GetComponents() {
      let destruction = component as PhysicalDestructionComponent;
      if IsDefined(destruction) && !destruction.IsFractured() {
        TandemObjects.Replaying(id, destruction.GetName(), entity.GetWorldPosition());
        TandemObjectSync.Trigger(destruction);
        this.LogSome(s"props: \(TandemNative.EntityHex(id)) part \(NameToString(destruction.GetName())) broke this session, whole here again: broken again");
        return;
      }
    }
  }

  // Another game's piece of an entity ours broke long since, its pieces
  // gone here: each game's debris is its own (props.md), said once.
  private func GoneHere(id: EntityID, player: Uint32) -> Void {
    this.m_gone += 1;
    if ArrayContains(this.m_goneIds, id) {
      return;
    }
    if ArraySize(this.m_goneIds) >= TandemPropSync.MaxMoving() {
      ArrayErase(this.m_goneIds, 0);
    }
    ArrayPush(this.m_goneIds, id);
    this.LogSome(s"props: player \(player) moves pieces of \(TandemNative.EntityHex(id)): ours broke long since, its pieces gone here");
  }

  // The part named `name` among its entity's (-1: none): its physical
  // mesh; a touch that named no mesh of its own (its collider), its first
  // mesh; an entity with no mesh, its collider so named, else its first.
  public static func PartOf(entity: ref<Entity>, name: CName) -> Int32 {
    if !IsDefined(entity) {
      return -1;
    }
    let index = 0;
    let first = -1;
    for component in entity.GetComponents() {
      let mesh = component as PhysicalMeshComponent;
      if IsDefined(mesh) {
        if Equals(mesh.GetName(), name) {
          return index;
        }
        if first < 0 {
          first = index;
        }
        index += 1;
      }
    }
    if first >= 0 {
      return first;
    }
    for component in entity.GetComponents() {
      let collider = component as ColliderComponent;
      if IsDefined(collider) {
        if Equals(collider.GetName(), name) {
          return index;
        }
        if first < 0 {
          first = index;
        }
        index += 1;
      }
    }
    return first;
  }

  private func Find(entity: EntityID) -> ref<Entity> {
    return GameInstance.FindEntityByID(this.GetGameInstance(), entity);
  }

  // A prop's body by its name: its placed entity's part, else the instance
  // of the world node so named (null: neither is in our world).
  public static func BodyIn(game: GameInstance, id: EntityID, part: Int32) -> ref<PhysicalBodyInterface> {
    let entity = GameInstance.FindEntityByID(game, id);
    if IsDefined(entity) {
      return TandemPropSync.Body(entity, part);
    }
    return TandemObjects.NodeBody(id, part) as PhysicalBodyInterface;
  }

  private func BodyOf(id: EntityID, part: Int32) -> ref<PhysicalBodyInterface> {
    return TandemPropSync.BodyIn(this.GetGameInstance(), id, part);
  }

  // Its body, none when gone here (broken, or one that reads the origin: a
  // piece of a fracture our world let go): a rest waits for one that is
  // (pair-same-spot 2026-12-06: the host's pieces read 0 0 0, the guest's
  // lay there, its pushes refused as Absent).
  private func LiveBodyOf(id: EntityID, part: Int32) -> ref<PhysicalBodyInterface> {
    let body = this.BodyOf(id, part);
    if IsDefined(body) && TandemPropSync.Gone(id, part, body.GetTransform()) {
      return null;
    }
    return body;
  }

  // ---- touches ----

  private func Touched(point: TandemStreamedPoint, ours: ref<PlayerPuppet>, here: Vector4, owns: Bool, now: Float) -> Void {
    let at = Vector4(point.x, point.y, point.z, 1.0);
    if Vector4.Distance(here, at) > TandemPropSync.Range() {
      return;
    }
    let entity = this.Find(point.entity);
    let part = TandemPropSync.PartOf(entity, point.name);
    if part < 0 {
      return;
    }
    // Every touch the engine told on a prop part (the report's count: did
    // PhysicalCollisionEvent reach a placed prop at all), followed or not:
    // counted after the filters, a prop moving by our push (followed) gave
    // none, and props-host's check could not pass.
    this.m_touched += 1;
    if this.Following(point.entity, part) || TandemObjects.PropTheirs(point.entity, part) || this.PlacingIndex(point.entity, part) >= 0 {
      return;
    }
    let body = TandemPropSync.Body(entity, part);
    if !IsDefined(body) || !body.IsSimulated() {
      return;
    }
    if owns {
      this.Start(point.entity, part, body, now);
      return;
    }
    // Not ours to simulate: our own touch is a push to the owner; any other
    // waits for its word.
    if this.Kicked(point.entity, part) {
      return;
    }
    let car = GetMountedVehicle(ours);
    let byUs = point.other == ours.GetEntityID() || (IsDefined(car) && point.other == car.GetEntityID());
    // Our put back settling (shoved out of what it overlaps): not a touch.
    if !TandemObjects.TouchAfterPutBack(byUs, this.SincePutBack(point.entity, part, now)) {
      return;
    }
    this.Kick(point.entity, part, body, byUs, now);
  }

  // A world node's body physics moves, or its engine woke (no entity, no
  // collision event: the plugin finds it): ours to follow, or a touch the
  // owner is told of.
  private func NodeTouched(touch: TandemPropEvent, owns: Bool, now: Float) -> Void {
    this.m_nodeTouched += 1;
    if this.Following(touch.entity, touch.part) || this.HeldIndex(touch.entity, touch.part) >= 0 || TandemObjects.PropTheirs(touch.entity, touch.part) || this.Kicked(touch.entity, touch.part) || this.PlacingIndex(touch.entity, touch.part) >= 0 {
      return;
    }
    let body = TandemObjects.NodeBody(touch.entity, touch.part) as PhysicalBodyInterface;
    if !IsDefined(body) {
      return;
    }
    if owns {
      this.Start(touch.entity, touch.part, body, now);
    } else if TandemObjects.TouchAfterPutBack(false, this.SincePutBack(touch.entity, touch.part, now)) {
      // Moving already: where it stood a moment ago is unknown, so its
      // place now (put back there if its owner says nothing). Found moving
      // soon after our put back: its settling (it falls from where it was
      // found moving), not a touch (pair-aggro 2026-12-06: put back 28
      // times, each found moving 0.27 s later).
      this.Kick(touch.entity, touch.part, body, false, now);
    }
  }

  // A world node's instance broke here (whatever broke it): told as any
  // break, every game breaks its own (Objects.reds); nothing of it to
  // follow or hold any more.
  private func NodeBroke(touch: TandemPropEvent) -> Void {
    this.StopFollowing(touch.entity, touch.part);
    this.Answered(touch.entity, touch.part);
    let at = Vector4(touch.x, touch.y, touch.z, 1.0);
    if TandemObjects.NodeBroke(touch.entity, touch.part, at) {
      this.LogSome(s"props: node \(TandemNative.EntityHex(touch.entity))/\(touch.part) broke here: told");
    }
  }

  // A part a break freed falls by the fracture, not by a touch the engine
  // tells: the game that runs the area follows it as one (pair-police-area
  // 2026-12-01: a lamp post's pole broke on both games, the owner said
  // nothing of it, and the other put its falling pole back where it stood).
  // Objects.reds calls this for every break played here.
  public static func Broken(game: GameInstance, entity: EntityID) -> Void {
    let sync = TandemPropSync.Get(game);
    if IsDefined(sync) && EntityID.IsDefined(entity) && !ArrayContains(sync.m_brokenIds, entity) {
      if ArraySize(sync.m_brokenIds) >= TandemPropSync.MaxMoving() {
        ArrayErase(sync.m_brokenIds, 0);
        ArrayErase(sync.m_brokenAt, 0);
      }
      ArrayPush(sync.m_brokenIds, entity);
      ArrayPush(sync.m_brokenAt, -1.0);
    }
  }

  // Each broken entity's simulated parts, for a second after the break
  // (the fracture frees them on a later frame), followed when ours.
  // script logic: a walk over the entity's components, each test an engine
  // read of that body (simulated, followed, held, another game's).
  private func FollowBroken(owns: Bool, now: Float) -> Void {
    let ids: array<EntityID>;
    let ats: array<Float>;
    let i = 0;
    while i < ArraySize(this.m_brokenIds) {
      let id = this.m_brokenIds[i];
      let at = this.m_brokenAt[i] < 0.0 ? now : this.m_brokenAt[i];
      if owns {
        let entity = this.Find(id);
        // Every part, its destruction pieces with them (a lamp post's pole
        // falls as a piece of its destruction component, not as a mesh:
        // devices.md §13.222).
        let part = 0;
        let body = TandemPropSync.Body(entity, part);
        while IsDefined(body) && part < TandemPropSync.MostParts() {
          // A body every game names alike (a destruction component still
          // whole is none: PartStep), simulated and not kinematic: a part
          // physics moves (one held kinematic stands where it stood).
          if TandemPropSync.PartStep(entity, part, 0.0, true) == 0 && body.IsSimulated() && !body.IsKinematic() && !this.BrokenFollowed(id, part) && !this.Following(id, part) && this.HeldIndex(id, part) < 0 && !TandemObjects.PropTheirs(id, part) && this.PlacingIndex(id, part) < 0 {
            ArrayPush(this.m_brokenParts, id);
            ArrayPush(this.m_brokenPart, part);
            this.Start(id, part, body, now);
          }
          part += 1;
          body = TandemPropSync.Body(entity, part);
        }
      }
      if now - at < 1.0 && now >= at {
        ArrayPush(ids, id);
        ArrayPush(ats, at);
      }
      i += 1;
    }
    this.m_brokenIds = ids;
    this.m_brokenAt = ats;
    if ArraySize(ids) == 0 {
      ArrayClear(this.m_brokenParts);
      ArrayClear(this.m_brokenPart);
    }
  }

  private func BrokenFollowed(entity: EntityID, part: Int32) -> Bool {
    let i = 0;
    while i < ArraySize(this.m_brokenParts) {
      if this.m_brokenParts[i] == entity && this.m_brokenPart[i] == part {
        return true;
      }
      i += 1;
    }
    return false;
  }

  private func Following(entity: EntityID, part: Int32) -> Bool {
    for motion in this.m_moving {
      if motion.entity == entity && motion.part == part {
        return true;
      }
    }
    return false;
  }

  private func Kicked(entity: EntityID, part: Int32) -> Bool {
    for kick in this.m_kicks {
      if kick.entity == entity && kick.part == part {
        return true;
      }
    }
    return false;
  }

  // Ours: followed until it rests.
  private func Start(entity: EntityID, part: Int32, body: ref<PhysicalBodyInterface>, now: Float) -> Void {
    if ArraySize(this.m_moving) >= TandemPropSync.MaxMoving() {
      this.m_full += 1;
      return;
    }
    this.NoteOrigin(entity, part, body);
    // Ours now (the area came to us since our touch): a touch waiting for
    // another owner's word is put back no more (pair-police-area
    // 2026-12-01: a pole followed as ours, then put back 0.8 s later).
    this.Answered(entity, part);
    let motion = new TandemPropMotion();
    motion.entity = entity;
    motion.part = part;
    motion.body = body;
    let pose = body.GetTransform();
    motion.last = pose.position;
    motion.lastTurn = pose.orientation;
    motion.still = pose.position;
    motion.stillAt = now;
    motion.settle = pose.position;
    motion.settleAt = now;
    motion.startAt = now;
    motion.readAt = TandemClock.RealSeconds(this.GetGameInstance());
    ArrayPush(this.m_moving, motion);
    this.m_followed += 1;
    this.LogSome(s"props: \(TandemNative.EntityHex(entity)) part \(part) moves here: ours to say");
  }

  private func Kick(entity: EntityID, part: Int32, body: ref<PhysicalBodyInterface>, ours: Bool, now: Float) -> Void {
    if ArraySize(this.m_kicks) >= TandemPropSync.MaxMoving() {
      this.m_full += 1;
      return;
    }
    this.NoteOrigin(entity, part, body);
    let kick = new TandemPropKick();
    kick.entity = entity;
    kick.part = part;
    kick.body = body;
    kick.from = body.GetTransform();
    kick.at = now;
    kick.atExact = TandemClock.RealSeconds(this.GetGameInstance());
    kick.ours = ours;
    ArrayPush(this.m_kicks, kick);
  }

  // Seconds since our last put back of a body (none: an hour).
  private func SincePutBack(entity: EntityID, part: Int32, now: Float) -> Float {
    for putBack in this.m_putBacks {
      if putBack.entity == entity && putBack.part == part && now >= putBack.at {
        return now - putBack.at;
      }
    }
    return 3600.0;
  }

  // Our put back of a body, the newest kept (MaxMoving at most).
  private func NotePutBack(entity: EntityID, part: Int32, now: Float) -> Void {
    let kept: array<ref<TandemPropPutBack>>;
    let putBack = new TandemPropPutBack();
    putBack.entity = entity;
    putBack.part = part;
    putBack.at = now;
    ArrayPush(kept, putBack);
    for old in this.m_putBacks {
      if !(old.entity == entity && old.part == part) && ArraySize(kept) < TandemPropSync.MaxMoving() {
        ArrayPush(kept, old);
      }
    }
    this.m_putBacks = kept;
  }

  private func NoteOrigin(entity: EntityID, part: Int32, body: ref<PhysicalBodyInterface>) -> Void {
    for origin in this.m_origins {
      if origin.entity == entity && origin.part == part {
        return;
      }
    }
    if ArraySize(this.m_origins) >= 64 {
      return;
    }
    let origin = new TandemPropOrigin();
    origin.entity = entity;
    origin.part = part;
    origin.from = body.GetTransform();
    origin.kinematic = this.KinematicOf(entity, part, body);
    ArrayPush(this.m_origins, origin);
  }

  // (test reset) every prop moved since the last reset back where it first
  // stood, at rest (once physics has run: Place); answers how many.
  public func PutBackForTest() -> Int32 {
    this.ReleaseAll();
    let now = this.Now();
    let n = 0;
    for origin in this.m_origins {
      let body = this.BodyOf(origin.entity, origin.part);
      if IsDefined(body) {
        this.Place(origin.entity, origin.part, body, origin.from, origin.kinematic, now, "");
        n += 1;
      }
    }
    ArrayClear(this.m_origins);
    return n;
  }

  // ---- put somewhere ----

  private func Now() -> Float {
    return EngineTime.ToFloat(GameInstance.GetEngineTime(this.GetGameInstance()));
  }

  private func PlacingIndex(entity: EntityID, part: Int32) -> Int32 {
    let i = 0;
    while i < ArraySize(this.m_placing) {
      if this.m_placing[i].entity == entity && this.m_placing[i].part == part {
        return i;
      }
      i += 1;
    }
    return -1;
  }

  // Its own kinematic state: the one it had before we put it somewhere.
  private func KinematicOf(entity: EntityID, part: Int32, body: ref<PhysicalBodyInterface>) -> Bool {
    let i = this.PlacingIndex(entity, part);
    return i >= 0 ? this.m_placing[i].wasKinematic : body.IsKinematic();
  }

  // Puts a body at `where`: a world node's instance woken as the engine
  // wakes one before it moves (its draw is its body's from then), the body
  // touching nothing, kinematic there; once physics has run, given back
  // `wasKinematic`, its own collisions, asleep (Settle), and `line` logged.
  private func Place(entity: EntityID, part: Int32, body: ref<PhysicalBodyInterface>, where: Transform, wasKinematic: Bool, now: Float, line: String) -> Void {
    let i = this.PlacingIndex(entity, part);
    let placing: ref<TandemPropPlacing>;
    if i >= 0 {
      placing = this.m_placing[i];
    } else {
      TandemObjects.NodeWake(entity, part, false);
      placing = new TandemPropPlacing();
      placing.entity = entity;
      placing.part = part;
      ArrayPush(this.m_placing, placing);
    }
    placing.body = body;
    placing.wasKinematic = wasKinematic;
    placing.at = now;
    placing.line = line;
    // No damage while ours puts it, nor a second after: a rest that lands
    // it touching something shoves it once its collisions are back, and the
    // bag broke there (props-guest 2026-12-06); its break is its owner's.
    TandemObjects.NodeShield(entity, part, true);
    this.Freeze(entity, part, body);
    body.SetTransform(where);
  }

  // Held kinematic, touching nothing: kinematic first, then its filter
  // zeroed (PhysX: a dynamic body's filter changes while it is in its
  // island; research vehicles.md §13.234).
  // A world node's body whose filter is not known (its shapes' read off or
  // failed, feature `prop filters`, and its node names none: a dynamic mesh
  // node, most physical destruction nodes) keeps its collisions: held so it
  // may shove its neighbours, never zeroed for good (said once a node, with
  // the step that failed: NodeHoldWhy). A body gone here (Gone: a piece
  // our world let go has no actor, touching nothing) has nothing to hold
  // and keeps nothing colliding. A
  // placed entity keeps its own as before (no node by its name).
  private func Freeze(entity: EntityID, part: Int32, body: ref<PhysicalBodyInterface>) -> Void {
    body.SetIsKinematic(true);
    if TandemPropSync.Gone(entity, part, body.GetTransform()) || TandemObjects.NodeHold(entity, part, true) || TandemObjects.NodeState(entity, part) <= 0 {
      return;
    }
    this.SayColliding(entity, part);
  }

  // A body held with no shape (touching nothing for now: NodeHold) is read
  // again while held, at its next pose (once a second at most): shapes that
  // came are zeroed then (NodeRecheck); ones whose filters were not read
  // keep it colliding, said as Freeze says it. A piece let go since (Gone)
  // touches nothing.
  private func Recheck(entity: EntityID, part: Int32, body: ref<PhysicalBodyInterface>) -> Void {
    if TandemObjects.NodeRecheck(entity, part) >= 0 || TandemPropSync.Gone(entity, part, body.GetTransform()) {
      return;
    }
    this.SayColliding(entity, part);
  }

  // Held colliding: said once a node, with the step that failed.
  private func SayColliding(entity: EntityID, part: Int32) -> Void {
    if ArrayContains(this.m_collidingNodes, entity) {
      return;
    }
    if ArraySize(this.m_collidingNodes) >= 64 {
      ArrayErase(this.m_collidingNodes, 0);
    }
    ArrayPush(this.m_collidingNodes, entity);
    TandemDegraded.Fallback("prop held colliding", s"node \(TandemNative.EntityHex(entity)) (part \(part) first): \(TandemObjects.NodeHoldWhy())");
  }

  // Given back: its node's own collisions while still kinematic, its own
  // kinematic state, then asleep if dynamic (PhysX sleeps dynamic bodies
  // only; its release build does not check, §13.234).
  private static func Release(entity: EntityID, part: Int32, body: ref<PhysicalBodyInterface>, wasKinematic: Bool) -> Void {
    TandemObjects.NodeHold(entity, part, false);
    body.SetIsKinematic(wasKinematic);
    if !wasKinematic {
      TandemObjects.NodeSleep(entity, part);
    }
  }

  private func Settle(now: Float) -> Void {
    if ArraySize(this.m_placing) == 0 {
      return;
    }
    let still: array<ref<TandemPropPlacing>>;
    for placing in this.m_placing {
      if now - placing.at >= TandemPropSync.PlaceTime() || now < placing.at {
        TandemPropSync.Release(placing.entity, placing.part, placing.body, placing.wasKinematic);
        TandemObjects.NodeShield(placing.entity, placing.part, false);
        if StrLen(placing.line) > 0 {
          this.LogSome(placing.line);
        }
      } else {
        ArrayPush(still, placing);
        this.Recheck(placing.entity, placing.part, placing.body);
      }
    }
    this.m_placing = still;
  }

  // Ours now (another game's word holds it, or a push given here): no more
  // put anywhere. Its collisions back while still kinematic: a body given
  // a push next, dynamic, must not keep a zero filter (it would fall
  // through everything).
  private func StopPlacing(entity: EntityID, part: Int32) -> Void {
    let i = this.PlacingIndex(entity, part);
    if i >= 0 {
      ArrayErase(this.m_placing, i);
      TandemObjects.NodeHold(entity, part, false);
      TandemObjects.NodeShield(entity, part, false);
    }
  }

  // ---- ours, moving ----

  private func Follow(here: Vector4, now: Float) -> Void {
    if ArraySize(this.m_moving) == 0 {
      return;
    }
    let round = now - this.m_roundAt >= TandemPropSync.RoundTime() || now < this.m_roundAt;
    let still: array<ref<TandemPropMotion>>;
    for motion in this.m_moving {
      let pose = motion.body.GetTransform();
      if TandemPropSync.Gone(motion.entity, motion.part, pose) {
        // Broken here (its break is told: NodeBroke), or no body any more:
        // no rest to tell (pair-listen-far 2026-12-06: a node instance that
        // broke while followed was told at rest at 0 0 0).
        this.LogSome(s"props: \(TandemNative.EntityHex(motion.entity)) part \(motion.part) is gone here: no rest told");
        if motion.waiting {
          // A push it was given waits for our word: answered (pair-arms
          // 2026-12-06: the guest's put back 2 s later, three times).
          let broken = TandemObjects.NodeState(motion.entity, motion.part) == 3;
          let answer = TandemObjects.PushAnswer(true, broken, true, true, false);
          this.Refuse(motion.entity, motion.part, motion.pusher, answer == 2, "pushed (gone since)");
        }
      } else if this.FollowOne(motion, pose, now, round) {
        ArrayPush(still, motion);
      }
    }
    this.m_moving = still;
    if round {
      this.m_roundAt = now;
      TandemObjects.PropsRound(here);
    }
  }

  // A body is gone: its world node's instance broken here, or a body that
  // reads the origin (a destruction piece let go, its entity streamed out).
  public static func Gone(entity: EntityID, part: Int32, pose: Transform) -> Bool {
    let at = pose.position;
    return TandemObjects.NodeState(entity, part) == 3 || (at.X == 0.0 && at.Y == 0.0 && at.Z == 0.0);
  }

  // One of ours, read this tick: told moving (on a round) or at rest. True:
  // it still moves.
  private func FollowOne(motion: ref<TandemPropMotion>, pose: Transform, now: Float, round: Bool) -> Bool {
    // Exact: a float clock moves by 1/128 s past 65 536 s, as much as a
    // frame, and the velocity told would be 0 or twice its own.
    let exact = TandemClock.RealSeconds(this.GetGameInstance());
    let dt = TandemClock.Between(motion.readAt, exact);
    let velocity = Vector4(0.0, 0.0, 0.0, 0.0);
    if dt > 0.0 {
      velocity = (pose.position - motion.last) / dt;
    }
    let turned = motion.lastTurn;
    motion.last = pose.position;
    motion.lastTurn = pose.orientation;
    motion.readAt = exact;
    if Vector4.Distance(pose.position, motion.still) > TandemPropSync.RestMove() {
      motion.still = pose.position;
      motion.stillAt = now;
    }
    if Vector4.Distance(pose.position, motion.settle) > TandemPropSync.SettleMove() {
      motion.settle = pose.position;
      motion.settleAt = now;
    }
    let step = TandemObjects.PropFollow(now - motion.stillAt, now - motion.settleAt, now - motion.startAt);
    if step > 0 {
      TandemObjects.PropRested(motion.entity, motion.part, pose.position, pose.orientation);
      this.m_rested += 1;
      if step == 1 {
        this.LogSome(s"props: \(TandemNative.EntityHex(motion.entity)) part \(motion.part) at rest at (\(pose.position.X) \(pose.position.Y) \(pose.position.Z)): told");
      } else {
        this.Quieten(motion, pose, step == 2 ? "settled (within 10 cm for 2 s)" : "followed 20 s");
      }
      return false;
    }
    if round {
      TandemObjects.PropMoving(motion.entity, motion.part, pose.position, pose.orientation, velocity, turned, dt);
      motion.waiting = false;
    }
    return true;
  }

  // One of ours that never came under 1 cm in half a second (rocking or
  // jittering on what it lies on, or moving on and on), told at rest where
  // it is: asleep there so that it stays (PhysX sleeps dynamic bodies only,
  // §13.234), until something touches it again (pair-crowd-crossings
  // 2026-12-21: a lamp post's piece told moving for over a minute).
  private func Quieten(motion: ref<TandemPropMotion>, pose: Transform, how: String) -> Void {
    this.m_settled += 1;
    let at = s"(\(pose.position.X) \(pose.position.Y) \(pose.position.Z))";
    let name = s"\(TandemNative.EntityHex(motion.entity)) part \(motion.part)";
    let kinematic = motion.body.IsKinematic();
    if !kinematic && TandemObjects.SetBodySleeping(motion.body) {
      this.LogSome(s"props: \(name) \(how) at \(at): told at rest, asleep");
      return;
    }
    let why = kinematic ? "kinematic" : "no SetIsSleeping";
    TandemDegraded.Fallback("prop awake", s"\(name) \(how) at \(at): told at rest, awake (\(why))");
  }

  // ---- theirs ----

  private func HeldIndex(entity: EntityID, part: Int32) -> Int32 {
    let i = 0;
    while i < ArraySize(this.m_held) {
      if this.m_held[i].entity == entity && this.m_held[i].part == part {
        return i;
      }
      i += 1;
    }
    return -1;
  }

  // Another game moves a prop: our instance is held to its word.
  private func Hold(event: TandemPropEvent) -> Void {
    let entity = this.Find(event.entity);
    // A piece of a fracture ours has not played yet: held from the owner's
    // next round once it has (PartHere: heard again as a new motion).
    let here = this.PartHere(event.entity, event.part);
    if here == 1 {
      TandemObjects.PropHearAgain(event.entity, event.part);
      return;
    }
    // A piece of a break ours played long since, gone here: nothing to hold.
    if here == 3 {
      this.GoneHere(event.entity, event.player);
      return;
    }
    let body = here == 0 ? this.BodyOf(event.entity, event.part) : null;
    // A piece our world let go (its body reads the origin: no actor of its
    // own any more, touching nothing; or a node's instance broken here):
    // nothing to hold, as a push on it is refused (pair-remote-turret
    // 2026-12-21: piece 7 gone here two seconds before, held, its filter
    // unread for want of an actor: "prop held colliding").
    if IsDefined(body) && TandemPropSync.Gone(event.entity, event.part, body.GetTransform()) {
      this.m_gone += 1;
      this.LogSome(s"props: player \(event.player) moves \(TandemNative.EntityHex(event.entity)) part \(event.part): gone here, nothing to hold");
      return;
    }
    if !IsDefined(body) {
      // Not in our world (far, not streamed in): its rest comes with the record.
      if IsDefined(entity) {
        TandemDegraded.Fallback("prop not held", s"prop \(TandemNative.EntityHex(event.entity)) part \(event.part) of player \(event.player): no physical body of that index here");
      }
      return;
    }
    // Ours stops speaking for it (two games moved it at once: the first won).
    this.StopFollowing(event.entity, event.part);
    this.Answered(event.entity, event.part);
    if this.HeldIndex(event.entity, event.part) >= 0 {
      return;
    }
    if ArraySize(this.m_held) >= TandemPropSync.MaxMoving() {
      this.m_full += 1;
      return;
    }
    this.NoteOrigin(event.entity, event.part, body);
    let held = new TandemPropHeld();
    held.entity = event.entity;
    held.part = event.part;
    held.owner = event.player;
    held.body = body;
    held.wasKinematic = this.KinematicOf(event.entity, event.part, body);
    this.StopPlacing(event.entity, event.part);
    // A world node's instance woken as the engine wakes one before it moves
    // (its draw its body's from then); its body touches nothing while held
    // (it would shove and break its neighbours, and itself: props-guest
    // 2026-12-05).
    // Nor takes damage here: its break is that game's (NodeShield).
    TandemObjects.NodeWake(event.entity, event.part, false);
    TandemObjects.NodeShield(event.entity, event.part, true);
    this.Freeze(event.entity, event.part, body);
    ArrayPush(this.m_held, held);
    this.m_heldCount += 1;
    this.LogSome(s"props: player \(event.player) moves \(TandemNative.EntityHex(event.entity)) part \(event.part): held to its word");
  }

  private func StopFollowing(entity: EntityID, part: Int32) -> Void {
    let still: array<ref<TandemPropMotion>>;
    for motion in this.m_moving {
      if !(motion.entity == entity && motion.part == part) {
        ArrayPush(still, motion);
      }
    }
    this.m_moving = still;
  }

  // The owner's word came for a prop we touched: nothing to put back.
  private func Answered(entity: EntityID, part: Int32) -> Void {
    let still: array<ref<TandemPropKick>>;
    for kick in this.m_kicks {
      if !(kick.entity == entity && kick.part == part) {
        ArrayPush(still, kick);
      }
    }
    this.m_kicks = still;
  }

  private func Draw() -> Void {
    if ArraySize(this.m_held) == 0 {
      return;
    }
    let still: array<ref<TandemPropHeld>>;
    for held in this.m_held {
      let pose = TandemObjects.PropDrawn(held.entity, held.part);
      if pose.found {
        let where = Transform(Vector4(pose.x, pose.y, pose.z, 1.0), Quaternion(pose.qi, pose.qj, pose.qk, pose.qr));
        held.body.SetTransform(where);
        ArrayPush(still, held);
        this.Recheck(held.entity, held.part, held.body);
      } else {
        // Its game went quiet with no rest (it left): ours again.
        TandemPropSync.Release(held.entity, held.part, held.body, held.wasKinematic);
        TandemObjects.NodeShield(held.entity, held.part, false);
        this.LogSome(s"props: \(TandemNative.EntityHex(held.entity)) part \(held.part): player \(held.owner) said nothing more: back to our physics");
      }
    }
    this.m_held = still;
  }

  // Where another game's prop came to rest (or the record's, `checked`).
  private func Rest(event: TandemPropEvent) -> Void {
    let rest = Transform(Vector4(event.x, event.y, event.z, 1.0), Quaternion(event.qi, event.qj, event.qk, event.qr));
    let index = this.HeldIndex(event.entity, event.part);
    let body: ref<PhysicalBodyInterface>;
    let wasKinematic = false;
    if index >= 0 {
      body = this.m_held[index].body;
      wasKinematic = this.m_held[index].wasKinematic;
      ArrayErase(this.m_held, index);
    } else {
      // A piece of a fracture not played here yet: the record's rest is put
      // once it has (Check).
      let here = this.PartHere(event.entity, event.part);
      body = here == 0 ? this.LiveBodyOf(event.entity, event.part) : null;
      wasKinematic = IsDefined(body) && this.KinematicOf(event.entity, event.part, body);
    }
    this.StopFollowing(event.entity, event.part);
    this.Answered(event.entity, event.part);
    if !IsDefined(body) {
      // Not in our world, or gone here: put there when it is (Check).
      return;
    }
    this.m_placed += 1;
    // Said once it is there (Settle); put once (Check).
    this.Place(event.entity, event.part, body, rest, wasKinematic, this.Now(), s"props: player \(event.player)'s \(TandemNative.EntityHex(event.entity)) part \(event.part) at rest at (\(event.x) \(event.y) \(event.z)): put there");
    TandemObjects.PropPut(event.entity, event.part, rest.position, false);
  }

  // Another V pushed a prop our game runs: ours gives it that speed, or
  // answers why not (props::AnswerPush): never left to wait.
  private func Give(event: TandemPropEvent) -> Void {
    let body = this.BodyOf(event.entity, event.part);
    let gone = IsDefined(body) && TandemPropSync.Gone(event.entity, event.part, body.GetTransform());
    let broken = TandemObjects.NodeState(event.entity, event.part) == 3;
    let following = this.Following(event.entity, event.part);
    let answer = TandemObjects.PushAnswer(IsDefined(body), broken, gone, following, ArraySize(this.m_moving) >= TandemPropSync.MaxMoving());
    if answer >= 2 {
      // Not ours to give (pair-listen-far 2026-12-06: a node's instance
      // broken here, whole on the guest; pair-arms 2026-12-06: a body that
      // read 0 0 0 here, given and dropped as gone in one tick). Broken
      // here: theirs breaks; no body here: theirs is its game's to say.
      this.Refuse(event.entity, event.part, event.player, answer == 2, "pushed");
      return;
    }
    if answer == 1 {
      // Moving already (our puppet of that V pushed it here): our states
      // answer it, or our refusal if it goes before one is told.
      this.Waits(event.entity, event.part, event.player);
      return;
    }
    let velocity = Vector4(event.vx, event.vy, event.vz, 0.0);
    this.StopPlacing(event.entity, event.part);
    TandemObjects.NodeWake(event.entity, event.part, false);
    body.SetIsKinematic(false);
    if !TandemObjects.SetBodyVelocity(body, velocity) {
      TandemDegraded.Fallback("prop velocity", "this body's velocity setter is not there: the push is given as an impulse of a nominal mass");
      body.AddLinearImpulse(velocity * TandemPropSync.Mass(), true);
    }
    this.m_given += 1;
    this.Start(event.entity, event.part, body, EngineTime.ToFloat(GameInstance.GetEngineTime(this.GetGameInstance())));
    this.Waits(event.entity, event.part, event.player);
    this.LogSome(s"props: player \(event.player) pushed \(TandemNative.EntityHex(event.entity)) part \(event.part): given here");
  }

  // A push on one of ours waits for our word: our next state of it, else
  // our refusal if it goes before (Follow).
  private func Waits(entity: EntityID, part: Int32, player: Uint32) -> Void {
    for motion in this.m_moving {
      if motion.entity == entity && motion.part == part {
        motion.pusher = player;
        motion.waiting = true;
      }
    }
  }

  // Another V's push ours cannot give, answered (proto::PropRefused).
  private func Refuse(entity: EntityID, part: Int32, player: Uint32, broken: Bool, what: String) -> Void {
    TandemObjects.PropRefuse(entity, part, player, broken);
    this.LogSome(s"props: player \(player) \(what) \(TandemNative.EntityHex(entity)) part \(part), \(broken ? "broken here" : "no body here"): refused");
  }

  // The game our push went to cannot give it (proto::PropRefused): broken in
  // its world, ours breaks as its did; no such body in its world, or its
  // world took no word of it in time (it stands still: a menu, its V's death
  // screen), or our game speaks for it already (the host's answer: our
  // word on it heard within 2 s), ours to say (our endpoint lets our word on
  // it pass), followed as ours. Either way nothing waits for its word any
  // more.
  private func Refused(event: TandemPropEvent, now: Float) -> Void {
    this.Answered(event.entity, event.part);
    let hex = TandemNative.EntityHex(event.entity);
    let body = this.BodyOf(event.entity, event.part);
    if event.kind == 7 {
      let broke = false;
      if IsDefined(body) {
        let pose = body.GetTransform();
        broke = TandemObjects.NodeBreak(event.entity, event.part, pose.position);
      }
      this.LogSome(s"props: \(hex) part \(event.part) is broken in player \(event.player)'s world: \(broke ? "broken here too" : "none here to break")");
      return;
    }
    if IsDefined(body) && !this.Following(event.entity, event.part) {
      this.Start(event.entity, event.part, body, now);
    }
    let why = event.kind == 9 ? s"player \(event.player)'s world took no word of it in time" : event.kind == 10 ? "our game speaks for it already" : s"it is not in player \(event.player)'s world";
    this.LogSome(s"props: \(hex) part \(event.part): \(why): ours to say");
  }

  // Our touches on others' props: told once the prop moved (its speed
  // since the touch), put back where it stood if the owner said nothing,
  // dropped if it never moved (props::KickStep).
  private func Answer(now: Float) -> Void {
    if ArraySize(this.m_kicks) == 0 {
      return;
    }
    let still: array<ref<TandemPropKick>>;
    for kick in this.m_kicks {
      // Every touch on our instance that moved it is told, our V's or not:
      // the owner's game may not have seen its cause (soak-guest
      // 2026-12-05: a touch in a fight, never told, put back 2 s later).
      let pose = kick.body.GetTransform();
      let moved = Vector4.Distance(pose.position, kick.from.position);
      let step = TandemObjects.KickStep(kick.told, moved, kick.told ? now - kick.toldAt : now - kick.at);
      // Our instance broke since (here, or as its owner's: Refused): nothing
      // to tell or put back.
      if TandemPropSync.Gone(kick.entity, kick.part, pose) {
        step = 3;
      }
      let since = TandemClock.Between(kick.atExact, TandemClock.RealSeconds(this.GetGameInstance()));
      if step == 1 && since > 0.0 {
        let velocity = (pose.position - kick.from.position) / since;
        TandemObjects.PropPushed(kick.entity, kick.part, kick.from.position, velocity);
        kick.told = true;
        kick.toldAt = now;
        this.m_kicked += 1;
        this.LogSome(s"props: \(kick.ours ? "our V pushed" : "a touch on") \(TandemNative.EntityHex(kick.entity)) part \(kick.part), \(Vector4.Length(velocity)) m/s: asked its owner");
      }
      if step == 2 {
        this.Place(kick.entity, kick.part, kick.body, kick.from, false, now, "");
        this.NotePutBack(kick.entity, kick.part, now);
        this.m_putBack += 1;
        TandemDegraded.Fallback("prop put back", s"prop \(TandemNative.EntityHex(kick.entity)) part \(kick.part): the game that runs our area said nothing of it in 2 s: put back where it stood");
      } else if step != 3 {
        ArrayPush(still, kick);
      }
    }
    this.m_kicks = still;
  }

  // Once a second: the record's rests round our V, where our world put
  // the prop elsewhere (a late joiner, a prop moved before we came), each
  // put once (props::Placed: a body that will not stay is left alone).
  private func Check(here: Vector4) -> Void {
    for rest in TandemObjects.PropsAround(here, TandemPropSync.Reach()) {
      let busy = this.Following(rest.entity, rest.part) || this.HeldIndex(rest.entity, rest.part) >= 0 || TandemObjects.PropTheirs(rest.entity, rest.part) || this.PlacingIndex(rest.entity, rest.part) >= 0;
      // A piece of a fracture not played here yet: looked at next second;
      // none here, or gone here (our break of it long since): none to put.
      let step = busy ? 0 : this.PartHere(rest.entity, rest.part);
      busy = busy || step == 1;
      let body = busy || step >= 2 ? null : this.LiveBodyOf(rest.entity, rest.part);
      if IsDefined(body) {
        let pose = body.GetTransform();
        if TandemObjects.PropDue(rest.entity, rest.part, pose.position) {
          this.Rest(rest);
        }
      } else if !busy {
        TandemObjects.PropPut(rest.entity, rest.part, here, true);
      }
    }
  }

  private func ReleaseAll() -> Void {
    for held in this.m_held {
      TandemPropSync.Release(held.entity, held.part, held.body, held.wasKinematic);
      TandemObjects.NodeShield(held.entity, held.part, false);
    }
    ArrayClear(this.m_held);
    ArrayClear(this.m_moving);
    ArrayClear(this.m_kicks);
    ArrayClear(this.m_putBacks);
  }

  // ---- commands (tools/game.sh cmd props ...) ----

  public func Command(command: String) -> Void {
    let game = this.GetGameInstance();
    let ours = GetPlayer(game);
    let words = StrSplit(command, " ");
    let verb = ArraySize(words) > 1 ? words[1] : "";
    if Equals(verb, "") {
      TandemNative.Log(TandemObjects.PropsReport());
      TandemNative.Log(TandemObjects.NodePropsReport());
      TandemNative.Log(s"props: here: \(this.m_touched) touch(es), \(this.m_nodeTouched) node touch(es), \(this.m_followed) followed, \(this.m_rested) rest(s) told (\(this.m_settled) settled), \(this.m_heldCount) held, \(this.m_placed) put at rest, \(this.m_kicked) push(es) asked, \(this.m_given) given, \(this.m_putBack) put back, \(this.m_full) past the cap, \(this.m_gone) piece(s) gone here; now \(ArraySize(this.m_moving)) ours moving, \(ArraySize(this.m_held)) held");
      return;
    }
    if !IsDefined(ours) {
      return;
    }
    if Equals(verb, "at") {
      let word = ArraySize(words) > 2 ? words[2] : "";
      TandemNative.Log(s"props: \(word) \(TandemPropSync.Where(game, TandemObjects.EntityFromHex(TandemPropSync.HexOf(word)), TandemPropSync.PartIn(word)))");
      return;
    }
    if Equals(verb, "parts") {
      let word = ArraySize(words) > 2 ? words[2] : "";
      TandemPropSync.LogParts(GameInstance.FindEntityByID(game, TandemObjects.EntityFromHex(TandemPropSync.HexOf(word))), word);
      return;
    }
    if Equals(verb, "breakables") {
      let reach = ArraySize(words) > 2 ? StringToFloat(words[2]) : 0.0;
      TandemPropSync.FindBreakables(game, ours, reach > 0.0 ? reach : TandemPropSync.FindRadius());
      return;
    }
    if Equals(verb, "nodes") {
      let reach = ArraySize(words) > 2 ? StringToFloat(words[2]) : 0.0;
      TandemPropSync.LogNodes(game, ours, reach > 0.0 ? reach : TandemPropSync.FindRadius());
      return;
    }
    if Equals(verb, "find") {
      let radius = ArraySize(words) > 2 ? StringToFloat(words[2]) : 0.0;
      TandemPropSync.FindAround(game, ours, radius > 0.0 ? radius : TandemPropSync.FindRadius());
      return;
    }
    // The prop named (a word of 16 hex digits, HEX/PART for a part past 0:
    // a known prop, found by its entity, streamed in near V), else the one
    // V looks at. A test's
    // teleport leaves V looking level, over the low props (b30); rays cast
    // down instead crashed the game at the command (5cca1232, reverted).
    let hex = "";
    let part = 0;
    let speed = TandemPropSync.PushSpeed();
    // `toward`: pushed toward our V, not away (a test push clear of what
    // stands beyond the prop: the bag pushed into the postal box broke).
    let toward = false;
    let w = 2;
    while w < ArraySize(words) {
      let word = words[w];
      if Equals(word, "toward") {
        toward = true;
      } else if StrLen(word) >= 16 {
        hex = TandemPropSync.HexOf(word);
        part = TandemPropSync.PartIn(word);
      } else {
        speed = StringToFloat(word);
      }
      w += 1;
    }
    let object: ref<GameObject>;
    if StrLen(hex) > 0 {
      object = GameInstance.FindEntityByID(game, TandemObjects.EntityFromHex(hex)) as GameObject;
      if !IsDefined(object) {
        let node = TandemObjects.NodeBody(TandemObjects.EntityFromHex(hex), part) as PhysicalBodyInterface;
        if IsDefined(node) {
          this.NodeCommand(verb, TandemObjects.EntityFromHex(hex), part, node, speed, toward, ours);
          return;
        }
      }
    } else {
      object = GameInstance.GetTargetingSystem(game).GetLookAtObject(ours, true, true);
    }
    let body = IsDefined(object) ? TandemPropSync.Body(object, part) : null;
    if !IsDefined(body) || !EntityID.IsStatic(object.GetEntityID()) {
      // Which case it was, and how V looks (the sine of its view's pitch):
      // props-host saw none at any spot from 2026-11-29 on.
      let forward = GameInstance.GetCameraSystem(game).GetActiveCameraForward();
      let why = StrLen(hex) > 0 ? s"\(hex) is not in our world" : "no object looked at";
      if IsDefined(object) {
        why = s"\(TandemNative.EntityHex(object.GetEntityID())) (\(NameToString(object.GetClassName()))) \(IsDefined(body) ? "is not placed (a dynamic entity)" : "has no physics body")";
      }
      TandemNative.Log(s"props: V looks at no placed entity with a physical mesh: \(why); view \(forward.Z) up");
      return;
    }
    let id = object.GetEntityID();
    if Equals(verb, "look") {
      let pose = body.GetTransform();
      TandemNative.Log(s"props: looks at \(TandemNative.EntityHex(id)) (\(NameToString(object.GetClassName()))) part \(part) at \(pose.position.X) \(pose.position.Y) \(pose.position.Z) simulated \(body.IsSimulated()) kinematic \(body.IsKinematic()), \(FloatToStringPrec(TandemPropSync.FromEntity(object, body), 1)) m from its entity");
    } else if Equals(verb, "push") && (body.IsKinematic() || !body.IsSimulated()) {
      // Kinematic by design (a vending machine), or static (not simulated:
      // niwaki-plaza's ElectricLight, whose push moved nothing and told no
      // touch, props-host 2026-12-05): no physics moves it in any game, so
      // neither does our test push.
      TandemNative.Log(s"props: \(TandemNative.EntityHex(id)) (\(NameToString(object.GetClassName()))) is \(body.IsKinematic() ? "kinematic" : "static"): not a physics prop, not pushed");
    } else if Equals(verb, "push") {
      let way = Vector4.Normalize(object.GetWorldPosition() - ours.GetWorldPosition());
      let along = toward ? -speed : speed;
      let velocity = Vector4(way.X * along, way.Y * along, 1.0, 0.0);
      let now = EngineTime.ToFloat(GameInstance.GetEngineTime(game));
      // As our V's touch: ours to move, else a push to the owner.
      if TandemArea.Owns() || this.m_you == 0u {
        body.SetIsKinematic(false);
        if !TandemObjects.SetBodyVelocity(body, velocity) {
          body.AddLinearImpulse(velocity * TandemPropSync.Mass(), true);
        }
        if this.m_you != 0u {
          this.Start(id, part, body, now);
        }
        TandemNative.Log(s"props: pushed \(TandemNative.EntityHex(id)) at \(speed) m/s: ours");
      } else {
        this.Kick(id, part, body, true, now);
        body.SetIsKinematic(false);
        if !TandemObjects.SetBodyVelocity(body, velocity) {
          body.AddLinearImpulse(velocity * TandemPropSync.Mass(), true);
        }
        TandemNative.Log(s"props: pushed \(TandemNative.EntityHex(id)) at \(speed) m/s: another game runs our area");
      }
    } else {
      TandemNative.Log(s"props: unknown command: \(command) (props, props look [HEX[/PART]], props push [M/S] [toward] [HEX[/PART]], props at HEX[/PART], props parts HEX, props find [M], props breakables [M], props nodes [M], props break HEX/PART)");
    }
  }

  // (test) `props look` and `props push` on a world node's body: a push
  // as a touch's, its instance woken by its hit listener as a touch's first
  // hit wakes it (a node body kinematic until an impulse,
  // turnDynamicOnImpulse, turns dynamic), its speed given; ours to follow
  // once the plugin finds it woken or moving (as any touch of a node), else
  // a push to the owner.
  private func NodeCommand(verb: String, id: EntityID, part: Int32, body: ref<PhysicalBodyInterface>, speed: Float, toward: Bool, ours: ref<PlayerPuppet>) -> Void {
    let pose = body.GetTransform();
    let name = s"\(TandemNative.EntityHex(id))/\(part)";
    if Equals(verb, "break") {
      // (test) As a hit past its threshold would: broken here, then told.
      if TandemObjects.NodeBreak(id, part, pose.position) {
        let told = TandemObjects.NodeBroke(id, part, pose.position);
        TandemNative.Log(s"props: broke node \(name) here: \(told ? "told" : "not told")");
      } else {
        TandemNative.Log(s"props: node \(name) does not break (state \(TandemObjects.NodeState(id, part)))");
      }
      return;
    }
    if Equals(verb, "look") {
      TandemNative.Log(s"props: looks at node \(name) at \(pose.position.X) \(pose.position.Y) \(pose.position.Z) simulated \(body.IsSimulated()) kinematic \(body.IsKinematic())");
      return;
    }
    if !Equals(verb, "push") || !body.IsSimulated() {
      TandemNative.Log(s"props: node \(name): \(body.IsSimulated() ? "unknown command" : "static: not a physics prop, not pushed")");
      return;
    }
    let way = Vector4.Normalize(pose.position - ours.GetWorldPosition());
    let along = toward ? -speed : speed;
    let velocity = Vector4(way.X * along, way.Y * along, 1.0, 0.0);
    let now = EngineTime.ToFloat(GameInstance.GetEngineTime(this.GetGameInstance()));
    let theirs = !TandemArea.Owns() && this.m_you != 0u;
    // Where it stood (the test reset puts it back there).
    this.NoteOrigin(id, part, body);
    if theirs {
      this.Kick(id, part, body, true, now);
    }
    // Woken as our V's touch wakes it (its hit listener): the scan finds
    // that wake, however briefly it moves (a bag pushed into the box beside
    // it stopped before the scan came round, props-host 2026-12-05).
    TandemObjects.NodeWake(id, part, true);
    body.SetIsKinematic(false);
    if !TandemObjects.SetBodyVelocity(body, velocity) {
      body.AddLinearImpulse(velocity * TandemPropSync.Mass(), true);
    }
    TandemNative.Log(s"props: pushed node \(name) at \(speed) m/s: \(theirs ? "another game runs our area" : "ours")");
  }

  // (test) The world node bodies within `radius` m of our V (props nodes
  // [M]), nearest first, each as it stands.
  public static func LogNodes(game: GameInstance, ours: ref<PlayerPuppet>, radius: Float) -> Void {
    let here = ours.GetWorldPosition();
    let bodies = TandemObjects.NodeBodies(here, radius);
    for node in bodies {
      let body = TandemObjects.NodeBody(node.entity, node.part) as PhysicalBodyInterface;
      let at = Vector4(node.x, node.y, node.z, 1.0);
      if IsDefined(body) {
        TandemNative.Log(s"props: node \(TandemNative.EntityHex(node.entity))/\(node.part) at \(FloatToStringPrec(node.x, 2)) \(FloatToStringPrec(node.y, 2)) \(FloatToStringPrec(node.z, 2)), \(FloatToStringPrec(Vector4.Distance(here, at), 1)) m: simulated \(body.IsSimulated()) kinematic \(body.IsKinematic())");
      }
    }
    TandemNative.Log(s"props: nodes within \(radius) m: \(ArraySize(bodies)) body(ies); \(TandemObjects.NodePropsReport())");
  }

  // (test) A word naming a prop's part: HEX (part 0) or HEX/PART.
  public static func HexOf(word: String) -> String {
    return StrLen(word) > 16 ? StrLeft(word, 16) : word;
  }
  public static func PartIn(word: String) -> Int32 {
    return StrLen(word) > 17 ? StringToInt(StrRight(word, StrLen(word) - 17)) : 0;
  }

  // (test) Each part of an entity, how it stands (props parts HEX): a
  // break frees some (break_prop, tools/scenario.sh, reads them before and
  // after it).
  public static func LogParts(entity: ref<Entity>, word: String) -> Void {
    if !IsDefined(entity) {
      TandemNative.Log(s"props: parts of \(word): not in our world");
      return;
    }
    let hex = TandemNative.EntityHex(entity.GetEntityID());
    let part = 0;
    let body = TandemPropSync.Body(entity, part);
    while IsDefined(body) && part < TandemPropSync.MostParts() {
      let pose = body.GetTransform();
      TandemNative.Log(s"props: part \(part) of \(hex) at \(FloatToStringPrec(pose.position.X, 2)) \(FloatToStringPrec(pose.position.Y, 2)) \(FloatToStringPrec(pose.position.Z, 2)) simulated \(body.IsSimulated()) kinematic \(body.IsKinematic())");
      part += 1;
      body = TandemPropSync.Body(entity, part);
    }
    TandemNative.Log(s"props: parts of \(hex) (\(NameToString(entity.GetClassName()))): \(part)");
  }

  // Where a prop's part is in our world: its body's place, its entity's,
  // how it stands (test query prop HEX[/PART]; props at HEX[/PART]);
  // "gone": a body that reads the origin (Gone).
  public static func Where(game: GameInstance, id: EntityID, part: Int32) -> String {
    let sync = TandemPropSync.Get(game);
    let entity = GameInstance.FindEntityByID(game, id);
    if TandemObjects.NodeState(id, part) == 3 {
      return "broken";
    }
    let body = TandemPropSync.BodyIn(game, id, part);
    if !IsDefined(body) {
      return "none";
    }
    let pose = body.GetTransform();
    if TandemPropSync.Gone(id, part, pose) {
      return "gone";
    }
    let how = "still";
    if TandemObjects.PropTheirs(id, part) {
      how = "held";
    } else if IsDefined(sync) && sync.Following(id, part) {
      how = "moving";
    }
    // A world node's body has no entity: its own place.
    let at = IsDefined(entity) ? entity.GetWorldPosition() : pose.position;
    return s"\(FloatToStringPrec(pose.position.X, 2)) \(FloatToStringPrec(pose.position.Y, 2)) \(FloatToStringPrec(pose.position.Z, 2)) \(how) kinematic \(body.IsKinematic()) entity \(FloatToStringPrec(at.X, 2)) \(FloatToStringPrec(at.Y, 2)) \(FloatToStringPrec(at.Z, 2))";
  }

  // (test) An entity's first physical mesh (none: its parts are colliders).
  public static func FirstMesh(entity: ref<Entity>) -> ref<PhysicalMeshComponent> {
    for component in entity.GetComponents() {
      let mesh = component as PhysicalMeshComponent;
      if IsDefined(mesh) {
        return mesh;
      }
    }
    return null;
  }

  // (test) Its first part physics moves (-1: none), of its first eight.
  public static func MovingPart(entity: ref<Entity>) -> Int32 {
    let part = 0;
    while part < 8 {
      let body = TandemPropSync.Body(entity, part);
      if !IsDefined(body) {
        return -1;
      }
      if body.IsSimulated() && !body.IsKinematic() {
        return part;
      }
      part += 1;
    }
    return -1;
  }

  // (test) How far a body lies from its entity's place (0: no body).
  public static func FromEntity(entity: ref<Entity>, body: ref<PhysicalBodyInterface>) -> Float {
    if !IsDefined(entity) || !IsDefined(body) {
      return 0.0;
    }
    let pose = body.GetTransform();
    return Vector4.Distance(pose.position, entity.GetWorldPosition());
  }

  // (test) The physics props within `radius` m of our V (props find [M];
  // find_prop, tools/scenario.sh): placed game objects (a static id, the
  // touch hook's) whose part 0 (a physical mesh, else a collider: Body)
  // physics moves, simulated and not kinematic, as `props look` and
  // `props push` take them, its body within FindPlaced() of its entity (in
  // the physics world). A car or a puppet is not a prop (each has its own
  // sync). Entity queries, no ray (a ray cast down crashed the game at the
  // command, 5cca1232): the game's entity list
  // (PlayerDevelopmentData.ScaleNPCsToPlayerLevel walks it) and the
  // targeting system's (GetEntitiesAroundObject, as `parity`). Logs each
  // found, then why the others were passed over and the nearest.
  // script logic: a test command's search, engine queries only.
  public static func FindAround(game: GameInstance, ours: ref<PlayerPuppet>, radius: Float) -> Void {
    let here = ours.GetWorldPosition();
    let listed = GameInstance.GetEntityList(game);
    let targeted = ours.GetEntitiesAroundObject(radius);
    let all = listed;
    for entity in targeted {
      ArrayPush(all, entity);
    }
    let seen: array<Uint64>;
    let tally = new TandemPropTally();
    let found = 0;
    let nearest = "none";
    let nearestAt = radius + 1.0;
    for entity in all {
      let at = IsDefined(entity) ? entity.GetWorldPosition() : here;
      let id = IsDefined(entity) ? entity.GetEntityID() : EntityID.FromHash(0ul);
      let hash = EntityID.ToHash(id);
      let distance = Vector4.Distance(here, at);
      if IsDefined(entity) && EntityID.IsStatic(id) && distance <= radius && !ArrayContains(seen, hash) {
        ArrayPush(seen, hash);
        let body = TandemPropSync.Body(entity, 0);
        if tally.Passed(entity, body) {
          found += 1;
          let object = entity as GameObject;
          let hex = TandemNative.EntityHex(id);
          if found <= TandemPropSync.FindShown() {
            let pose = body.GetTransform();
            TandemNative.Log(s"props: found \(hex) (\(NameToString(object.GetClassName()))) part 0 at \(pose.position.X) \(pose.position.Y) \(pose.position.Z), \(FloatToStringPrec(distance, 1)) m: simulated true kinematic false");
          }
          if distance < nearestAt {
            nearestAt = distance;
            nearest = s"\(hex) (\(NameToString(object.GetClassName()))) at \(FloatToStringPrec(distance, 1)) m";
          }
        }
      }
    }
    TandemNative.Log(s"props: find within \(radius) m: \(ArraySize(listed)) listed, \(ArraySize(targeted)) targeted; \(ArraySize(seen)) placed, \(tally.Report()); \(found) physics prop(s), nearest \(nearest)");
  }

  // (test) What a break could make a prop of (props breakables [M];
  // break_prop, tools/scenario.sh): placed game objects within `radius` m
  // of our V with a destruction component not fractured yet and a body
  // (a lamp post, a road sign: the break frees a part of it). One without
  // a body breaks into pieces no script reaches (a DestructibleMasterDevice
  // near the test field: 0 bodies, props-guest 2026-12-05): passed over,
  // counted by class. Entity queries, no ray, as `props find`.
  // script logic: a test command's search, engine queries only.
  public static func FindBreakables(game: GameInstance, ours: ref<PlayerPuppet>, radius: Float) -> Void {
    let here = ours.GetWorldPosition();
    let listed = GameInstance.GetEntityList(game);
    let targeted = ours.GetEntitiesAroundObject(radius);
    let all = listed;
    for entity in targeted {
      ArrayPush(all, entity);
    }
    let seen: array<Uint64>;
    let bodiless = new TandemPropTally();
    let found = 0;
    let broken = 0;
    for entity in all {
      let object = entity as GameObject;
      let id = IsDefined(object) ? object.GetEntityID() : EntityID.FromHash(0ul);
      let hash = EntityID.ToHash(id);
      let at = IsDefined(object) ? object.GetWorldPosition() : here;
      let distance = Vector4.Distance(here, at);
      if IsDefined(object) && EntityID.IsStatic(id) && distance <= radius && !ArrayContains(seen, hash) {
        ArrayPush(seen, hash);
        let parts = object.TandemDestructionParts();
        let whole = 0;
        for part in parts {
          if !part.IsFractured() {
            whole += 1;
          }
        }
        let bodies = 0;
        while bodies < TandemPropSync.MostParts() && IsDefined(TandemPropSync.Body(object, bodies)) {
          bodies += 1;
        }
        if ArraySize(parts) > 0 && whole == 0 {
          broken += 1;
        } else if whole > 0 && bodies == 0 {
          bodiless.Count(object.GetClassName());
        } else if whole > 0 {
          found += 1;
          TandemNative.Log(s"props: breakable \(TandemNative.EntityHex(id)) (\(NameToString(object.GetClassName()))) at \(at.X) \(at.Y) \(at.Z), \(FloatToStringPrec(distance, 1)) m: \(whole) part(s) whole, \(bodies) body(ies)");
        }
      }
    }
    TandemNative.Log(s"props: breakables within \(radius) m: \(found) with a body, \(broken) broken already, without a body: \(bodiless.Classes())");
  }
}

// (test) Why `props find` passed over each placed entity round V: no body,
// a static one, a kinematic one (by class), one away from its entity, one
// that moves on no prop (a car, a puppet, no game object); and, among
// those, what else moves (a part past 0) or breaks (a destruction
// component), for a search that finds none to say what the place has.
public class TandemPropTally {
  public let bodies: Int32;
  public let colliders: Int32;
  public let still: Int32;
  public let kinematic: Int32;
  public let away: Int32;
  public let others: Int32;
  public let deeper: Int32;
  public let breaking: Int32;
  public let classes: array<CName>;
  public let counts: array<Int32>;

  // script logic: a test command's sorting of what it read, each test an
  // engine read of the entity or its body.
  public func Passed(entity: ref<Entity>, body: ref<PhysicalBodyInterface>) -> Bool {
    for component in entity.GetComponents() {
      if IsDefined(component as PhysicalDestructionComponent) {
        this.breaking += 1;
        break;
      }
    }
    if !IsDefined(body) {
      return false;
    }
    this.bodies += 1;
    if !IsDefined(TandemPropSync.FirstMesh(entity)) {
      this.colliders += 1;
    }
    if !body.IsSimulated() || body.IsKinematic() {
      if body.IsSimulated() {
        this.kinematic += 1;
        this.Count(entity.GetClassName());
      } else {
        this.still += 1;
      }
      if TandemPropSync.MovingPart(entity) > 0 {
        this.deeper += 1;
      }
      return false;
    }
    if TandemPropSync.FromEntity(entity, body) > TandemPropSync.FindPlaced() {
      // Its body is not where its entity stands: no body in the physics
      // world (a SurveillanceCamera's read 2,500 m off, axes swapped, and a
      // push moved nothing, props-host 2026-12-05).
      this.away += 1;
      return false;
    }
    if !IsDefined(entity as GameObject) || IsDefined(entity as VehicleObject) || IsDefined(entity as ScriptedPuppet) {
      this.others += 1;
      return false;
    }
    return true;
  }

  public func Count(name: CName) -> Void {
    let i = 0;
    while i < ArraySize(this.classes) {
      if Equals(this.classes[i], name) {
        this.counts[i] += 1;
        return;
      }
      i += 1;
    }
    ArrayPush(this.classes, name);
    ArrayPush(this.counts, 1);
  }

  // The classes counted, eight at most ("none": no class).
  public func Classes() -> String {
    let names = "";
    let i = 0;
    while i < ArraySize(this.classes) && i < 8 {
      names += s"\(i > 0 ? ", " : "")\(NameToString(this.classes[i])) \(this.counts[i])";
      i += 1;
    }
    return StrLen(names) > 0 ? names : "none";
  }

  public func Report() -> String {
    let names = this.Classes();
    return s"\(this.bodies) with a body (\(this.colliders) by a collider only), \(this.still) static, \(this.kinematic) kinematic (\(names)), \(this.away) away from their entity, \(this.others) moving but no prop (a car, a puppet, no game object), \(this.deeper) moving past part 0, \(this.breaking) with a destruction component";
  }
}

// A placed entity's physics body touched something (the engine's own
// notice, PhysicalCollisionEvent), on whatever thread: a read of the event
// and a queue, nothing else; Props.reds acts on the tick.
public abstract class TandemPropTouch {
  // Below this the touch is a body settling, not a push (the event's
  // impulse, as the engine gives it).
  public static func MinImpulse() -> Float { return 1.0; }

  public static func Queue(object: ref<GameObject>, evt: ref<PhysicalCollisionEvent>) -> Void {
    if !TandemNative.IsStarted() || !IsDefined(evt) {
      return;
    }
    let id = object.GetEntityID();
    // Only a placed prop has the same name in every game.
    if !EntityID.IsStatic(id) || evt.impulse < TandemPropTouch.MinImpulse() {
      return;
    }
    let other = evt.otherEntity as Entity;
    let otherId = IsDefined(other) ? other.GetEntityID() : EntityID.FromHash(0ul);
    let mine = evt.myComponent as IComponent;
    let name = IsDefined(mine) ? mine.GetName() : n"None";
    TandemStreaming.QueuePoint(TandemPointKind.PropTouch(), id, otherId, name, evt.worldPosition, Cast<Int32>(evt.impulse * 100.0));
  }
}

@addMethod(GameObject)
protected cb func OnPhysicalCollisionEvent(evt: ref<PhysicalCollisionEvent>) -> Bool {
  TandemPropTouch.Queue(this, evt);
  return false;
}
