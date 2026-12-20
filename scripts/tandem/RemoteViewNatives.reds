// A V's remote view's rules, asked of the plugin (plugin/src/remote_view_natives.cpp,
// tandem/remote_views.hpp; docs/architecture/remote-views.md). Keep the two
// in sync: tools/check-natives.py checks them with Natives.reds. Pure: any
// thread may call them (the takeover's hook, Hacks.reds).

public native class TandemRemoteRules extends IScriptable {
  // What our V controls: 1 camera, 2 turret, 4 another device the takeover
  // holds (`held`), 3 a car driven remotely, 5 a partner's eyes (`optics`);
  // -1 none.
  public static native func Sort(held: Bool, camera: Bool, turret: Bool, car: Bool, optics: Bool) -> Int32
  // The takeover's own NoCameraControl, our V's remote view (and, through a
  // partner's optics, its NoMovement).
  public static native func IsOwnRestriction(noCameraControl: Bool, noMovement: Bool, on: Bool, sort: Int32, questHeld: Bool) -> Bool
  // Our V's time bubble's centre: `view` while it has one, else `body`.
  public static native func Centre(on: Bool, view: Vector4, body: Vector4) -> Vector4
  // Another player's remote view: its sort (-1: none).
  public static native func SortOf(player: Uint32) -> Int32
  // Where it is (W 0: none, or not said).
  public static native func ViewOf(player: Uint32) -> Vector4
  // Its time bubble's centre: its view while it says one, else `body`.
  public static native func CentreOf(player: Uint32, body: Vector4) -> Vector4
  // A seat (`inVehicle`) in a slot that is not the remote drive's.
  public static native func Seated(inVehicle: Bool, slot: CName) -> Bool
  // A Seat's slot is our own car's driven remotely (n"tandemRemote").
  public static native func IsRemoteSlot(slot: CName) -> Bool
  // Who else drives this shared vehicle remotely (0: nobody).
  public static native func RemoteDriverOf(traffic: Uint32) -> Uint32
  // Whose a car is for a takeover (0: ours to take): `you` our player (0: no
  // session), `copyOwner` its copy's owner, `traffic` its shared id.
  public static native func CarHolder(you: Uint32, copyOwner: Uint32, traffic: Uint32) -> Uint32
  // A refused takeover: the refusing player's own car (else it drives it).
  public static native func RefusedTheirs(player: Uint32, copyOwner: Uint32, carOwner: Uint32) -> Bool
  // The car our V drives remotely is a car of ours.
  public static native func OurOwnCar(copyOwner: Uint32, shared: Uint32, playerVehicle: Bool, taken: Bool) -> Bool
  // Our view sampled against the last: 0 the same, 1 changed (nothing to
  // say), 2 a new view, 3 back in its body.
  public static native func Changed(lastSort: Int32, sameObject: Bool, on: Bool, sort: Int32) -> Int32
  // A held device that is no sensor device, not said for it yet.
  public static native func SayUnshared(on: Bool, sort: Int32, sensor: Bool, said: Bool) -> Bool
  // Our remote view as an Activity: 0 as said, 1 said again, 2 a new one.
  public static native func SayView(lastKind: Int32, lastEntry: Int32, entry: Int32, lastDevice: Uint64, device: Uint64, lastTraffic: Uint32, traffic: Uint32, moved: Float) -> Int32
  // The factor our V is slowed by in another's bubble (`still`: dead or
  // mounted; `remote`: in a remote view).
  public static native func SelfFactor(factor: Float, still: Bool, remote: Bool) -> Float
}
