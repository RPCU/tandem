// The world's objects' natives (plugin/src/objects_natives.cpp). Keep the two
// in sync: tools/check-natives.py checks them with Natives.reds.

// Something of the world for our game to show (Objects.reds).
public native struct TandemObjectEvent {
  // 1 something broke in another game, 2 a device's fire, 3 a turret in
  // another player's hands, 4 our claim on a turret refused (another player
  // holds it)
  native let kind: Int32;
  // 1: whose game saw it break; 2 (seen, lost): whose V; 3: whose hands;
  // 4: who holds it
  native let player: Uint32;
  // 1: the placed entity it is a part of (none: the world's); 2 to 4: the device
  native let entity: EntityID;
  // 1: its destruction component
  native let name: CName;
  // where (3: where it points; plain floats: the script VM aligns struct
  // locals to 8)
  native let x: Float;
  native let y: Float;
  native let z: Float;
  // 1: the level of destruction; 2: 0 idle, 1 aim, 2 shot, 3 seen, 4 lost;
  // 3: 1 firing, 2 let go
  native let value: Int32;
  // 2: 0 none, 1 a shared NPC, 2 a placed entity, 3 a player
  native let targetKind: Int32;
  // 2: the NPC, or the player
  native let target: Uint32;
  // 2: the placed entity
  native let targetEntity: EntityID;
  // 1: as it happens (devices::FreshBreak): its pieces fall now; else a
  // break of the session's past (the record's, a late joiner's replay)
  native let fresh: Bool;
}

// A physics prop for our game to show (Props.reds; docs/architecture/props.md).
public native struct TandemPropEvent {
  // 1 another game's prop starts to move, 2 a prop came to rest (another
  // game's word, or the record round our V), 3 another V pushed a prop our
  // game runs, 4 a world node's body physics moves here (NodeTouches), 5 a
  // world node's body (NodeBodies), 6 a world node's instance broke here
  // (NodeTouches), 7 our push on another game's prop refused there: broken
  // in its world, 8 the same: no such body in its world (ours to say from
  // now; proto::PropRefused), 9 the same: its world took no word of it in
  // time, 10 the host's answer: our game speaks for it already
  native let kind: Int32;
  // 1, 2: whose game; 3: whose V; 7 to 10: whose game refused
  native let player: Uint32;
  // or a world node's name (props::NodeId)
  native let entity: EntityID;
  // its body's index among the entity's physical components, or its instance's
  native let part: Int32;
  // 2: where it rests; 3: where the pusher's instance stood; 4, 5: where it
  // is (plain floats: the script VM aligns struct locals to 8)
  native let x: Float;
  native let y: Float;
  native let z: Float;
  // 2: its pose
  native let qi: Float;
  native let qj: Float;
  native let qk: Float;
  native let qr: Float;
  // 3: the velocity the push gave it; 4: vx its speed
  native let vx: Float;
  native let vy: Float;
  native let vz: Float;
}

// Where another game's moving prop is drawn now.
public native struct TandemPropPose {
  // false: no word for it lately (its game went quiet: let it go)
  native let found: Bool;
  native let owner: Uint32;
  native let x: Float;
  native let y: Float;
  native let z: Float;
  native let qi: Float;
  native let qj: Float;
  native let qk: Float;
  native let qr: Float;
}

public native class TandemObjects extends IScriptable {
  // Something broke in our game: a destruction component of a placed entity
  // (entity and name), or a piece of the world at a place. True: the others
  // are told (false: the echo of a break we replayed, or told already).
  public static native func Broke(entity: EntityID, name: CName, position: Vector4, level: Int32) -> Bool
  // Another game's break that waited for our V, replayed now: its echo is
  // not told.
  public static native func Replaying(entity: EntityID, name: CName, position: Vector4)
  // A device's fire. Host: our turret turned to a target (kind 1), shot at
  // it (2), follows nobody (0); the target a shared NPC, a player, a placed
  // entity, else the place. Guest: our copy locked our own V (3), lost it (4).
  public static native func Fire(entity: EntityID, kind: Int32, npc: Uint32, player: Uint32, target: EntityID, position: Vector4)
  // A turret in our V's hands: where it points, whether it fires (flags 1),
  // or that we let go of it (2); 4: `entity` is its place's key (PlaceKey).
  public static native func Hands(entity: EntityID, position: Vector4, flags: Int32)
  // A held device no id names (a spawned one): the key of its place, and
  // the place a key names (W 1).
  public static native func PlaceKey(position: Vector4) -> EntityID
  public static native func PlaceOf(key: EntityID) -> Vector4
  // What the others' games say since the last call.
  public static native func TakeEvents() -> array<TandemObjectEvent>
  // A new session, or its end: nothing broken is remembered (the queue of
  // what the others said is kept: the net thread empties it between sessions).
  public static native func Reset()
  public static native func Report() -> String
  // (the parity dump) the session's record of what broke: its pieces and
  // digest, the same on every game that heard it all.
  public static native func Record() -> String
  // ---- physics props (Props.reds) ----
  // A prop our game runs moves: its state for this round (its spin read
  // from its orientation `seconds` before, props::SpinOf).
  public static native func PropMoving(entity: EntityID, part: Int32, position: Vector4, orientation: Quaternion, velocity: Vector4, previous: Quaternion, seconds: Float)
  // The round's states to the others, nearest to our V first. True: some went.
  public static native func PropsRound(ours: Vector4) -> Bool
  // A prop our game runs came to rest: the session's record.
  public static native func PropRested(entity: EntityID, part: Int32, position: Vector4, orientation: Quaternion)
  // Our V pushed our instance of a prop another game runs.
  public static native func PropPushed(entity: EntityID, part: Int32, position: Vector4, velocity: Vector4)
  // Another V's push on a prop our game runs that ours cannot give: the
  // answer to its game. `broken`: broken in our world (else no such body here).
  public static native func PropRefuse(entity: EntityID, part: Int32, player: Uint32, broken: Bool)
  // What the others said of props since the last call.
  public static native func TakeProps() -> array<TandemPropEvent>
  // Where another game's moving prop is drawn now (not found: let it go).
  public static native func PropDrawn(entity: EntityID, part: Int32) -> TandemPropPose
  // Another game moves this prop now.
  public static native func PropTheirs(entity: EntityID, part: Int32) -> Bool
  // Another game's motion of this prop not taken here (a piece waiting for
  // our fracture): its next state is heard as a new motion.
  public static native func PropHearAgain(entity: EntityID, part: Int32) -> Void
  // The record's rests within `radius` of `position` (at most 32); those
  // put farther are forgotten.
  public static native func PropsAround(position: Vector4, radius: Float) -> array<TandemPropEvent>
  // A touch on our instance of a prop another game runs, this tick: 0 wait,
  // 1 tell its owner, 2 put it back, 3 drop it (props::KickStep). `since`:
  // seconds since the tell when told, else since the touch.
  public static native func KickStep(told: Bool, moved: Float, since: Float) -> Int32
  // One of ours this tick: 0 moving, 1 at rest, 2 settled, 3 followed too
  // long (props::FollowOf). Seconds since it last moved 1 cm, since it last
  // moved 10 cm, since it was first followed.
  public static native func PropFollow(still: Float, settling: Float, followed: Float) -> Int32
  // A touch on our instance of a prop another game runs, `since` seconds
  // after our put back of it: true, told; false, its settling after our put
  // back (props::TouchAfterPutBack: our V's own touch is always told).
  public static native func TouchAfterPutBack(byUs: Bool, since: Float) -> Bool
  // Another game's push on a prop ours runs, or one given whose body went
  // before a state of it was told: 0 give it, 1 followed already, 2 refuse
  // it as broken here, 3 refuse it as no body here (props::AnswerPush).
  public static native func PushAnswer(body: Bool, broken: Bool, gone: Bool, following: Bool, full: Bool) -> Int32
  // Another game's part `part` of `entity`, ours having `solid` meshes and
  // colliders, `pieces` freed by our fractured destruction components before
  // `next`, the first not counted (0 none, 1 whole, 2 fractured, its pieces
  // not freed): 0 a body here, 1 wait for our fracture, 2 none here, 3 gone
  // here (our break of it long since), 4 break ours again (the session's
  // break, mended here) (props::PartHereOf, with when our game last saw it
  // break). `since`: seconds since the first word that waited; `rebroke`:
  // ours broke it again already.
  public static native func PartHere(entity: EntityID, part: Int32, solid: Int32, pieces: Int32, next: Int32, since: Float, rebroke: Bool) -> Int32
  // Whether the record's rest of this prop is to be put on our body now at
  // `pose` (once, never in a loop: props::Placed).
  public static native func PropDue(entity: EntityID, part: Int32, pose: Vector4) -> Bool
  // A rest put on our body at `rest`, or (`gone`) its body not in our world.
  public static native func PropPut(entity: EntityID, part: Int32, rest: Vector4, gone: Bool) -> Void
  // The body's own velocity, by its RTTI setter. False: not there.
  public static native func SetBodyVelocity(body: ref<IScriptable>, velocity: Vector4) -> Bool
  // The body asleep where it lies, by its RTTI setter; never a kinematic
  // one. False: not there.
  public static native func SetBodySleeping(body: ref<IScriptable>) -> Bool
  // Piece `piece` of a destruction component (the whole before its
  // fracture, its pieces after; null: no such piece, or `node props` off).
  public static native func PieceBody(component: ref<IScriptable>, piece: Int32) -> ref<IScriptable>
  // How many pieces it has now (1, the whole, before its fracture; 0: none,
  // or `node props` off).
  public static native func Pieces(component: ref<IScriptable>) -> Int32
  // ---- world node props (Props.reds) ----
  // The body of instance `part` of the world node named `node` here (null:
  // not streamed in, or `node props` off).
  public static native func NodeBody(node: EntityID, part: Int32) -> ref<IScriptable>
  // The node bodies physics moves, or its engine woke, within `radius` of
  // `position` (a share of the streamed nodes each call).
  public static native func NodeTouches(position: Vector4, radius: Float) -> array<TandemPropEvent>
  // (test) the node bodies within `radius` of `position`, the nearest 16.
  public static native func NodeBodies(position: Vector4, radius: Float) -> array<TandemPropEvent>
  public static native func NodePropsReport() -> String
  // How an instance of a world node stands here: 0 not in our world, 1
  // there (it never breaks), 2 there and whole (destructible), 3 broken.
  public static native func NodeState(node: EntityID, part: Int32) -> Int32
  // Break that instance here the engine's way (its fracture at `position`).
  // True: it broke now.
  public static native func NodeBreak(node: EntityID, part: Int32, position: Vector4) -> Bool
  // A world node's instance broke in our game: told as any break. True: the
  // others are told (not the echo of a break we replayed).
  public static native func NodeBroke(node: EntityID, part: Int32, position: Vector4) -> Bool
  // A world node's body held to another game's word touches nothing
  // (true: once it is kinematic), or has its own collisions again (false:
  // while it still is: the filter it had before, else its node's). False:
  // no world node's body by that name, or no filter of its own or its
  // node's to put back (left as it is, colliding).
  public static native func NodeHold(node: EntityID, part: Int32, held: Bool) -> Bool
  // Why the latest NodeHold that returned false did: the step that failed.
  public static native func NodeHoldWhy() -> String
  // A body NodeHold held with no shape, read again once a second at most:
  // 1 its shapes came and are zeroed, -1 they came unread (colliding, why in
  // NodeHoldWhy), 0 nothing done.
  public static native func NodeRecheck(node: EntityID, part: Int32) -> Int32
  // A world node's body given back dynamic sleeps where it was put; never a
  // kinematic one (PhysX sleeps dynamic bodies only). False: no world
  // node's body by that name.
  public static native func NodeSleep(node: EntityID, part: Int32) -> Bool
  // A world node's instance takes no damage while held to another game's
  // word or put somewhere by us (true), nor a second after it is let go
  // (false): its break is its owner's, never our placing's. False: no
  // destructible world node's body by that name.
  public static native func NodeShield(node: EntityID, part: Int32, held: Bool) -> Bool
  // Wake a world node's instance the engine's way before ours moves it
  // (touch: as our V's touch, which NodeTouches then finds; else for another
  // game's word). False: no such world node's body with a hit listener.
  public static native func NodeWake(node: EntityID, part: Int32, touch: Bool) -> Bool
  // The engine's fracture notice at this place is an instanced world node's
  // (its wake or its break, told by its name), not a piece of the world.
  public static native func NodeAt(position: Vector4) -> Bool
  // The instance a break's component names (-1: a destruction component's).
  public static native func NodePartOf(component: CName) -> Int32
  // A placed entity's id from its hex (EntityHex's): the tests' commands.
  public static native func EntityFromHex(text: String) -> EntityID
  public static native func PropsReport() -> String
}
