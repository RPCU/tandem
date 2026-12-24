// What a body being built asks of the plugin (plugin/src/body_natives.cpp,
// engine/slots.hpp). Keep the two in sync: tools/check-natives.py checks
// them with Natives.reds. Called from Codeware's Entity/Extract (a job
// thread): it touches only the component it is given.

public native class TandemBody extends IScriptable {
  // Adds the slot `name`, on `bone` at `offset` from it (no rotation), to a
  // slot component of an entity being built, where GetSlotTransform and the
  // mounting facility find it: "" when done (or it had that slot already),
  // else why not (nothing changed; the feature "body slots" off says so).
  public static native func AddSlot(component: ref<IComponent>, name: CName, bone: CName, offset: Vector4) -> String
  // Adds the passenger's seat `name` to a vehicle's OccupantSlots being
  // built, like its seat `like` and `offset` from it, in that seat's frame:
  // "" when done (or it had the seat already), else why not (nothing
  // changed; the feature "bike seat" off says so). PillionSeat.reds.
  public static native func AddSeat(component: ref<IComponent>, name: CName, like: CName, offset: Vector4) -> String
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
  // The same for our own V.
  public static native func PoseOwnBehindRider(entity: ref<Entity>, holds: Bool, rider: Bool, seat: Vector4) -> Void
  // (test) its arms there: 0 hold the rider, 1 the game's clip, 2 not drawn.
  public static native func PoseOwnBehindArms(mode: Int32) -> Void
  // engine::OwnHeadMoved, pillion::SettleWeight: how far our V's head is
  // moved behind a rider now, for its first-person camera.
  public static native func PillionEyes() -> Vector4
  // pillion::EyesFrom: `move`, in the bike's frame, in the camera's.
  public static native func PillionEyesFrom(move: Vector4, view: Quaternion, own: Quaternion, bike: Quaternion) -> Vector4
  public static native func PillionSettle(weight: Float, seated: Bool, seconds: Float) -> Float
  // pillion::FallsWith, Throw: the rider's hard exit takes the one behind.
  public static native func PillionFalls(kind: Int32, speed: Float) -> Bool
  public static native func PillionThrow(velocity: Vector4) -> Vector4
  // Names a slot component that is not attached yet and gives it an id of
  // its own (a Clone of another, to be added to the entity being built):
  // "" when done, else why not (nothing changed).
  public static native func RenameSlots(component: ref<IComponent>, name: CName, id: Uint64) -> String
}
