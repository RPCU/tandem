// Through a partner's optics: the natives (plugin/src/optics_natives.cpp;
// the rules: core tandem/optics.hpp). Keep the two in sync:
// tools/check-natives.py checks them with Natives.reds.

// Another player's view to show now (plain floats: the script VM aligns
// struct locals to 8).
public native struct TandemOpticsView {
  native let on: Bool;
  native let x: Float;
  native let y: Float;
  native let z: Float;
  native let i: Float;
  native let j: Float;
  native let k: Float;
  native let r: Float;
  native let fov: Float;
  // Seconds since its newest view came (negative: none heard).
  native let age: Float;
}

// Where our camera goes: a place and an orientation.
public native struct TandemOpticsEye {
  native let x: Float;
  native let y: Float;
  native let z: Float;
  native let i: Float;
  native let j: Float;
  native let k: Float;
  native let r: Float;
}

public native class TandemOpticsRules extends IScriptable {
  // May a look begin, does it go on: 0 yes, 1 no session, 2 not linked, 3
  // the partner elsewhere, 4 too far, 5 our V busy, 6 the partner looks
  // through another's, 7 its view stopped. `distance` negative: not known.
  public static native func MayLook(session: Bool, linked: Bool, theyElsewhere: Bool, theyLook: Bool, distance: Float, ourDown: Bool, ourMounted: Bool, ourScene: Bool, ourRemote: Bool, silent: Float) -> Int32
  public static native func KeepLooking(session: Bool, linked: Bool, theyElsewhere: Bool, theyLook: Bool, distance: Float, ourDown: Bool, ourMounted: Bool, ourScene: Bool, ourRemote: Bool, silent: Float) -> Int32
  // Its Text.reds key.
  public static native func KeyOf(why: Int32) -> String
  // The players looking through our optics now.
  public static native func Watchers() -> array<Uint32>
  // Whose optics another player looks through (0: none).
  public static native func TargetOf(player: Uint32) -> Uint32
  // Our view now (the active camera): false when not sent (nobody looks, a
  // private scene, another world).
  public static native func Submit(x: Float, y: Float, z: Float, i: Float, j: Float, k: Float, r: Float, fov: Float, elsewhere: Bool) -> Bool
  // Another player's view drawn now (on false: none, or its stream stopped).
  public static native func View(player: Uint32) -> TandemOpticsView
  // Our gaze off the partner's (X yaw, Y pitch, degrees) after one input of
  // the camera's axes (`vertical`: CameraMouseY or CameraY; `mouse`: a
  // mouse's), scaled by the zoom and clamped.
  public static native func Turned(yaw: Float, pitch: Float, vertical: Bool, value: Float, mouse: Bool, zoom: Float) -> Vector4
  // The partner's view turned by our gaze, without roll, a little ahead.
  public static native func EyeOf(x: Float, y: Float, z: Float, i: Float, j: Float, k: Float, r: Float, yaw: Float, pitch: Float) -> TandemOpticsEye
  // What the targeting look-at follows: 0 nothing, 1 the optics camera's
  // ray (`at` along `forward`), 2 our own V's eyes (`own` along
  // `ownForward`), 3 neither.
  public static native func Follows(found: Bool, lookAt: Vector4, at: Vector4, forward: Vector4, own: Vector4, ownForward: Vector4) -> Int32
}
