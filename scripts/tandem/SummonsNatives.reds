// Our summoned car's rules (plugin/src/summons_natives.cpp,
// tandem/summons.hpp, its doctests). Keep the two in sync:
// tools/check-natives.py checks them with Natives.reds. Pure: any thread.
public native class TandemSummonRules extends IScriptable {
  // It moves above MoveSpeed (m/s); at rest at or below RestSpeed.
  public static native func MoveSpeed() -> Float
  public static native func RestSpeed() -> Float
  // Our car's word this tick, its car found and the one said: 0 nothing,
  // 1 its transform (driving in), 2 said driving in, 3 said parked (its
  // last transform first, if said driving), 4 the same stuck en route,
  // 5 arrived (parked, honked and flashed on every copy). arrival: its
  // summon ended this tick, or earlier while it still rolled; still:
  // seconds at rest; checkDue: half a second since the last check;
  // fromSaid: metres from where it was said.
  public static native func OursStep(saidMoving: Bool, enRoute: Bool, arrival: Bool, speed: Float, still: Float, checkDue: Bool, fromSaid: Float) -> Int32
  // The arrival still to say after that step.
  public static native func ArrivalPending(arrival: Bool, step: Int32) -> Bool
}
