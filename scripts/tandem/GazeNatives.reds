// Our own look through another's eyes: the natives (plugin/src/
// gaze_natives.cpp; the rules: core tandem/gaze.hpp). Keep the two in sync:
// tools/check-natives.py checks them with Natives.reds.

// Where the picture is taken from, and how far it is turned off theirs
// (degrees, left and up).
public native struct TandemGazeView {
  native let x: Float;
  native let y: Float;
  native let z: Float;
  native let i: Float;
  native let j: Float;
  native let k: Float;
  native let r: Float;
  // Our own look holds it; theirs again, wholly (neither: on its way back).
  native let turned: Bool;
  native let theirs: Bool;
  native let yaw: Float;
  native let pitch: Float;
}

public native class TandemGazeRules extends IScriptable {
  // A look through someone's eyes begins, or is over.
  public static native func Clear() -> Void
  // The player's own camera settings and the game's scales; 0: not read;
  // `fov`: the picture's.
  public static native func Tune(mouseX: Float, mouseY: Float, mouseInvertX: Bool, mouseInvertY: Bool, padX: Float, padY: Float, padInvertX: Bool, padInvertY: Bool, mouseScale: Float, padScale: Float, fov: Float) -> Void
  // One event of a camera axis (`vertical`: CameraMouseY, CameraY); any thread.
  public static native func Input(vertical: Bool, mouse: Bool, value: Float) -> Void
  // (test) Turned by so many degrees, left and up.
  public static native func Turn(yaw: Float, pitch: Float) -> Void
  // Turn to what stands at `to`, seen from `from`.
  public static native func Toward(from: Vector4, to: Vector4) -> Void
  // May the picture be turned? `inHead`: it is taken from the watched V's eyes;
  // `tier`: that V's scene tier.
  public static native func Allowed(inHead: Bool, tier: Int32) -> Bool
  // Just before Step: how the vehicle they sit in is turned.
  public static native func Ride(i: Float, j: Float, k: Float, r: Float) -> Void
  // Each frame, from their view: the picture, `ahead` metres before their eyes.
  // `holds`: the scanner is up, a quickhack is being chosen.
  public static native func Step(x: Float, y: Float, z: Float, i: Float, j: Float, k: Float, r: Float, allowed: Bool, holds: Bool, ahead: Float) -> TandemGazeView
}
