// What a body being built asks of the plugin (plugin/src/body_natives.cpp,
// engine/slots.hpp). Keep the two in sync: tools/check-natives.py checks
// them with Natives.reds. AddSlot and RenameSlots are called from Codeware's
// Entity/Extract (a job thread): they touch only the component they are given.

public native class TandemBody extends IScriptable {
  // Adds the slot `name`, on `bone` at `offset` from it (no rotation), to a
  // slot component of an entity being built, where GetSlotTransform and the
  // mounting facility find it: "" when done (or it had that slot already),
  // else why not (nothing changed; the feature "body slots" off says so).
  public static native func AddSlot(component: ref<IComponent>, name: CName, bone: CName, offset: Vector4) -> String
  // Gives a bike in the world the passenger's seat `name` (its
  // OccupantSlots), like its seat `like` and `offset` from it, in that
  // seat's frame: "" when done (or it has the seat), else why not (nothing
  // changed; the feature "bike seat" off says so). TakeSeat: takes it back,
  // nobody in it. On the script tick. PillionSeat.reds.
  public static native func GiveSeat(component: ref<IComponent>, name: CName, like: CName, offset: Vector4) -> String
  public static native func TakeSeat(component: ref<IComponent>, name: CName) -> String
  // pillion::OfferFor, for the rider's seat of a bike in a session: 0 the
  // game's own answer, 1 the back seat, 2 nothing.
  public static native func PillionOffer(bike: Bool, partnerRides: Bool, hasBack: Bool, backFree: Bool, speed: Float) -> Int32
  public static native func MayTakeInstead(bike: Bool, driverSeat: Bool, askedDriverSeat: Bool) -> Bool
  // pillion::SeatOffset by the bike's seating template (W 0: no room known).
  public static native func PillionOffset(family: CName) -> Vector4
  // pillion::Holds: whether the body behind a rider holds it.
  public static native func PillionHolds(sitsBehind: Bool, gettingOff: Bool, left: Float) -> Bool
  // Game thread: a player's puppet behind a rider holds it (or, `rider`
  // false, rests its hands), or lets go (engine/posestream.hpp); `seat` W 0: off the bike, at once.
  public static native func PoseBehindRider(player: Uint32, holds: Bool, rider: Bool, seat: Vector4) -> Void
  // The same for our own V; `look`: where it looks, radians to the right.
  public static native func PoseOwnBehindRider(entity: ref<Entity>, holds: Bool, rider: Bool, seat: Vector4, look: Float) -> Void
  // (test) its arms there: 0 hold the rider, 1 the game's clip, 2 not drawn.
  public static native func PoseOwnBehindArms(mode: Int32) -> Void
  // Our own V's eyes behind a rider, where its head has them (from its own
  // seat: right, forward, up, metres); W: the pose's weight, 0 not held.
  public static native func PillionEyes() -> Vector4
  // pillion::EyesFault of the picture taken from `eyes` (as PillionEyes
  // gives them); "" nothing wrong. PillionToRider: how far the rider's body
  // is, `yaw` degrees to the right of straight ahead (9: not that way).
  public static native func PillionEyesFault(eyes: Vector4) -> String
  public static native func PillionToRider(eyes: Vector4, yaw: Float) -> Float
  // pillion::FallsWith, Throw: the rider's hard exit takes the one behind.
  public static native func PillionFalls(kind: Int32, speed: Float) -> Bool
  public static native func PillionThrow(velocity: Vector4) -> Vector4
  // Names a slot component that is not attached yet and gives it an id of
  // its own (a Clone of another, to be added to the entity being built):
  // "" when done, else why not (nothing changed).
  public static native func RenameSlots(component: ref<IComponent>, name: CName, id: Uint64) -> String
}
