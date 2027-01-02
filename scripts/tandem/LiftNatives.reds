// The lifts of our world and who rides them (docs/architecture/devices.md,
// "Riding a lift"), asked of the plugin (plugin/src/lift_natives.cpp, core
// tandem/lifts.hpp, its doctests). Keep the two in sync:
// tools/check-natives.py checks them.
public native class TandemLiftNative extends IScriptable {
  // A cabin where it is now, its movement (gamePlatformMovementState as a
  // number): the others' Vs and NPCs in it are drawn standing in it. Who
  // rides it: players by their ids, NPC proxies by their puppet ids.
  public static native func Seen(lift: EntityID, x: Float, y: Float, z: Float, movement: Int32) -> array<Uint32>
  // A body is still carried by it: said each tick until not.
  public static native func Carries(lift: EntityID) -> Bool
  // It left our world.
  public static native func Forget(lift: EntityID) -> Void
  // The session is over.
  public static native func Clear() -> Void
  // Any thread, each of these three. Whether this puppet rides one.
  public static native func Rides(puppet: Uint32) -> Bool
  // Whether another player's V is in this cabin.
  public static native func Aboard(lift: EntityID) -> Bool
  // Whether this lift, asked to leave `waited` seconds ago, waits for a V
  // beside it.
  public static native func Waits(lift: EntityID, waited: Float) -> Bool
  // The player a lift began to wait for since the last call (0: none).
  public static native func TakeAwaited() -> Uint32
  // Whether a body at `at` stands in a cabin at `cabin`.
  public static native func Inside(cabin: Vector4, at: Vector4) -> Bool
  // A lift's floor changed with no ride (last: as last seen, < 0 never).
  public static native func Jumped(movement: Int32, last: Int32, floor: Int32) -> Bool
  // Moving, and no quest holds it.
  public static native func OnItsWay(movement: Int32) -> Bool
}
