// Bosses' rules, asked of the plugin (plugin/src/boss_natives.cpp,
// tandem/bosses.hpp, its doctests; docs/architecture/bosses.md). Keep the
// two in sync: tools/check-natives.py checks them with Natives.reds. Pure:
// any thread.

public native class TandemBossRules extends IScriptable {
  // What a boss is to us: "boss", "chimera", "cerberus", "maxtac", "" none.
  public static native func Kind(chimera: Bool, cerberus: Bool, boss: Bool, maxtac: Bool) -> String
  // A status effect mirrored on its proxies; `type`: its
  // gamedataStatusEffectType's name.
  public static native func Mirrors(beingHacked: Bool, quickhack: Bool, daemon: Bool, interrupts: Bool, type: String) -> Bool
  // Owner, each tick: 1 say it, 2 it changed.
  public static native func SayState(effects: array<TweakDBID>, sentEffects: array<TweakDBID>, spots: array<Int32>, sentSpots: array<Int32>, now: Float, sentAt: Float) -> Int32
  // A proxy may wear its owner's word now (healths: fractions).
  public static native func WearReady(wordHealth: Float, health: Float, now: Float, pendingSince: Float) -> Bool
  // A proxy's weak spot against its owner's: 0 keep, 1 break, 2 lower.
  public static native func SpotFor(said: Int32, here: Float, dead: Bool) -> Int32
  // The game's boss bar on our HUD for it.
  public static native func BarWanted(fighting: Bool, distance: Float, hostile: Bool, hidden: Bool) -> Bool
  // What we queue on our V for its bar: 0 nothing, 1 ask it, 2 end it
  // (dead or gone: as vanilla on a boss's death; held: our HUD's bar holds it).
  public static native func BarFor(said: Bool, held: Bool, alive: Bool, fighting: Bool, distance: Float, hostile: Bool, hidden: Bool) -> Int32
  // Our V was hurt (health percents; last < 0: none yet).
  public static native func Hurt(last: Float, now: Float) -> Bool
  // The fighting boss nearest our V: its index, -1 none.
  public static native func NearestFighting(fighting: array<Bool>, distances: array<Float>) -> Int32
  // Whom it fought most (0: nobody).
  public static native func MainTarget(players: array<Uint32>, seconds: array<Float>) -> Uint32
  // The V whose fire broke a weak spot is given the fight.
  public static native func SpotCredit(by: Uint32, now: Float, at: Float) -> Bool
  // Both in a workspot this near: a paired animation (m).
  public static native func PairedWithin() -> Float
  // Its phase from its effects (AdamSmasher.Phase2...; 0: none).
  public static native func PhaseOf(effects: array<TweakDBID>) -> Int32
  // What the bosses' own AI asks of the player, asked of a remote V.
  public static native func InSmasherView(angleDegrees: Float) -> Bool
  public static native func CerberusDetects(detection: Float) -> Bool
  public static native func CloakedSeen(cloaked: Bool, detection: Float) -> Bool
  // A proxy plays its owner's new AI event: every one while it follows; on
  // its first word (it came late), the last one only when it is no pulse.
  public static native func PlaysAiEvent(firstWord: Bool, pulse: Bool) -> Bool
}
