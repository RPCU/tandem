// Takedowns' rules, asked of the plugin (plugin/src/takedown_natives.cpp,
// tandem/takedowns.hpp, its doctests). Keep the two in sync:
// tools/check-natives.py checks them. Pure: any thread. Actions: 1 grab, 2
// release, 3 takedown, 4 knockout, 5 animate, 6 finisher, 7 pick up, 8 drop,
// 9 throw, 10 dispose.

public native class TandemTakedownRules extends IScriptable {
  // An action's name in the log ("action N" for one unknown).
  public static native func KindName(kind: Int32) -> String
  // How a V holds the NPC after its action (1 grappled, 2 carried, 3 a
  // takedown's animation, 4 a finisher's; 0 let go): a guest's own action
  // on its proxy, the host's own on its NPC, and how long the host's hold
  // of a takedown or finisher lasts (0: until let go).
  public static native func GuestHold(kind: Int32) -> Int32
  public static native func HostHold(kind: Int32) -> Int32
  public static native func HostHoldFor(kind: Int32) -> Float
  // A guest's request, checked where the NPC lives: Early, then the reach
  // (Reach m, rewound) when NeedsReach, then Late, then the scene when
  // NeedsScene; the first refusal's reason stands (0: none).
  public static native func Early(body: Bool, puppet: Bool, heldByOther: Bool, kind: Int32, dead: Bool, defeated: Bool, unconscious: Bool) -> Int32
  public static native func NeedsReach(kind: Int32) -> Bool
  public static native func Reach() -> Float
  public static native func Late(kind: Int32, finisherHolds: Bool, dead: Bool, defeated: Bool, unconscious: Bool, held: Bool, heldByThem: Bool) -> Int32
  public static native func NeedsScene(kind: Int32) -> Bool
}
