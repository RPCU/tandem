// (test) Our V's god mode: "god on" (no damage), "god immortal" (hits taken,
// never under 1 % of its health), "god off" and a test reset.
//
// V's own god modes (AddGodMode) count only while V has no god-mode
// override: HasGodMode answers from the overrides when there are any. The
// test saves' V carries three Mortal overrides a quest left
// (q005_escape_konpeki_garage's "set mortality" nodes), so "god on" read
// "has false" and its V took every hit (pair-arms, 2026-12-06). A script
// adds an override only under the source SecondHeart (EnableOverride
// refuses any other), the one vanilla's Second Heart uses: the test's god
// mode is that override, and "god off" puts vanilla's back (Immortal, for
// a V with Second Heart). An override of a lower type wins (Invulnerable,
// then Immortal, then Mortal): engine-knowledge §13.224.
//
// "god immortal" (and "god on", in case a hit ignores god modes) also
// floors V's health at 1 % with its health pool's custom limit, which the
// stat pool system holds when a change lands: a hit's own floor
// (DrainStatPool's, 1 % for an Immortal target) is reckoned from the
// health before the frame's earlier hits land, and two in a frame emptied
// it (pair-arms: 10 %, then two shots of 12 % 1 ms apart, down).
public abstract class TandemGodMode {
  // The health floor (percent) of a V in a test's god mode: vanilla's for
  // an Immortal target (DrainStatPool, final.reds 2.50:179303).
  public static func Floor() -> Float {
    return 1.0;
  }

  // mode: 0 off, 1 immortal, 2 invulnerable. Logs what HasGodMode reads.
  public static func Set(game: GameInstance, player: ref<PlayerPuppet>, mode: Int32) -> Void {
    if !IsDefined(player) {
      return;
    }
    let id = player.GetEntityID();
    let gods = GameInstance.GetGodModeSystem(game);
    let pools = GameInstance.GetStatPoolsSystem(game);
    let stats = Cast<StatsObjectID>(id);
    let limit = pools.GetStatPoolValueCustomLimit(stats, gamedataStatPoolType.Health, true);
    if mode == 0 {
      gods.DisableOverride(id, n"SecondHeart");
      if GameInstance.GetStatsSystem(game).GetStatValue(stats, gamedataStatType.HasSecondHeart) > 0.0 {
        gods.EnableOverride(id, gameGodModeType.Immortal, n"SecondHeart");
      }
      // Our floor only: a perk's own limit stays.
      if AbsF(limit - TandemGodMode.Floor()) < 0.01 {
        pools.RequestSettingStatPoolValueCustomLimit(stats, gamedataStatPoolType.Health, 0.0, null, true);
      }
      return;
    }
    let type = mode == 2 ? gameGodModeType.Invulnerable : gameGodModeType.Immortal;
    let enabled = gods.EnableOverride(id, type, n"SecondHeart");
    pools.RequestSettingStatPoolValueCustomLimit(stats, gamedataStatPoolType.Health, TandemGodMode.Floor(), null, true);
    let invulnerable = gods.HasGodMode(id, gameGodModeType.Invulnerable);
    let immortal = gods.HasGodMode(id, gameGodModeType.Immortal);
    TandemNative.Log(s"god mode: our V's override \(mode == 2 ? "invulnerable" : "immortal") \(enabled), has invulnerable \(invulnerable), immortal \(immortal), health floor \(TandemGodMode.Floor()) % (was \(limit) %)");
  }
}
