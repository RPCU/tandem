// Our V is in combat while somebody hunts it, and no longer.
//
// The game's switch is the engine's count of the trackers that hold V as
// hostile, kept by V's own target tracker: "started" from the first, "stopped"
// from the last. V's death ends that tracker for good (research stealth.md
// §13.527), and a V that lies down in a session dies the engine's way, then
// gets up. One that went down in a fight stayed in combat for the rest of the
// game: joins, trades and fast travel refused, 16 scenarios on end
// (soak-guest, 2026-12-27); one that went down out of it entered no combat of
// its own game again. So the plugin keeps the count through a down
// (`hunter count`, engine/guards.cpp), and the engine's word stands. Below, for
// a V a session was with:
//
// - a count that was lost all the same (the feature off, a death before the
//   session): who hunts our V is looked for around it, both ways, until a load
//   gives it a new body;
// - the count kept, our V in combat for 10 s and nobody known who hunts it: a
//   line in the log, once a fight, and nothing else.
//
// What another game's NPCs hold is their owners' word (Stealth.reds): while it
// says our V is hunted, it is.

// The plugin keeps our V's count through a death / the count is lost.
@addField(PlayerPuppet)
public let tandemCountKept: Bool;

@addField(PlayerPuppet)
public let tandemCountLost: Bool;

// A session ran with this V: a V alone since its load is the game's own.
@addField(PlayerPuppet)
public let tandemShared: Bool;

// When its hunters were last looked for, and last found (or not needed).
@addField(PlayerPuppet)
public let tandemHuntLooked: Float;

@addField(PlayerPuppet)
public let tandemHuntSeen: Float;

// The odd combat was said, this fight.
@addField(PlayerPuppet)
public let tandemHuntSaid: Bool;

// Our V dies (PlayerPuppet.OnDeath, Revive.reds): the engine stops counting who
// hunts it, unless the plugin keeps the count.
@addMethod(PlayerPuppet)
public func TandemCountEnds() -> Void {
  this.tandemCountLost = this.tandemCountLost || !this.tandemCountKept;
}

public abstract class TandemHunted {
  // Metres around our V its hunters are looked for: a sniper's shot.
  public static func Reach() -> Float {
    return 200.0;
  }

  // Every frame. `you`: our player id, 0 out of a session.
  public static func Tick(game: GameInstance, now: Float, you: Uint32) -> Void {
    let player = GetPlayer(game);
    if !IsDefined(player) || !TandemHunted.Due(player, now, you) {
      return;
    }
    player.tandemHuntLooked = now;
    let kept = EntityID.FromHash(0ul);
    if you != 0u {
      kept = player.GetEntityID();
    }
    player.tandemCountKept = TandemNative.KeepHunterCount(kept);
    let held = player.tandemLocalTracked || player.IsInCombat() && !player.tandemHostTracked;
    player.tandemHuntSaid = player.tandemHuntSaid && held;
    TandemHunted.Ask(player, now, held, player.tandemHostTracked);
  }

  // The rule asked, with who is found around our V; while the engine counts,
  // for the log's sake alone.
  // script logic: what it saw to combat::HuntWordOf, and that word's call
  private static func Ask(player: ref<PlayerPuppet>, now: Float, held: Bool, others: Bool) -> Void {
    let hunter = player.tandemCountLost || held && !others && !player.tandemHuntSaid ? TandemHunted.By(player) : null;
    if !held || others || IsDefined(hunter) {
      player.tandemHuntSeen = now;
    }
    let quiet = now - player.tandemHuntSeen;
    let word = TandemCombatRules.HuntWord(held, others, IsDefined(hunter), player.tandemCountLost, quiet);
    if word == 1 || word == 2 {
      TandemHunted.Say(player, hunter);
    } else if word == 3 && !player.tandemHuntSaid {
      player.tandemHuntSaid = true;
      TandemNative.Log(s"combat: our V in combat by the engine's count, nobody known to hunt it for \(quiet) s (within \(TandemHunted.Reach()) m, or by another game's word): left as it is");
    }
  }

  // Twice a second, for a V a session is or was with (from its first tick).
  private static func Due(player: ref<PlayerPuppet>, now: Float, you: Uint32) -> Bool {
    if !player.tandemShared {
      player.tandemShared = you != 0u;
      player.tandemHuntSeen = now;
      return player.tandemShared;
    }
    return now - player.tandemHuntLooked >= 0.5 || now < player.tandemHuntLooked;
  }

  // The rule's word to the game's switch, the count lost: in for `hunter`, or
  // out.
  private static func Say(player: ref<PlayerPuppet>, hunter: ref<GameObject>) -> Void {
    player.TandemSetLocalTracked(IsDefined(hunter));
    if IsDefined(hunter) {
      TandemNative.Log(s"combat: \(EntityID.ToDebugStringDecimal(hunter.GetEntityID())) hunts our V, which the engine no longer says: in combat");
    } else {
      TandemNative.Log("combat: nobody hunts our V, which the engine no longer says: out of combat");
    }
  }

  // Somebody of this game that holds our V as hostile: an NPC with its brain
  // on (a proxy or one held back only keeps what it last knew), or a turret or
  // camera.
  public static func By(player: ref<PlayerPuppet>) -> ref<GameObject> {
    for npc in player.GetNPCsAroundObject(TandemHunted.Reach()) {
      if !npc.IsDead() && TandemProxies.Awake(npc) && TandemHunted.Holds(npc, npc.GetTargetTrackerComponent(), player) {
        return npc;
      }
    }
    for entity in player.GetEntitiesAroundObject(TandemHunted.Reach(), TSF_All(TSFMV.Obj_Sensor)) {
      let sensor = entity as SensorDevice;
      if IsDefined(sensor) && TandemHunted.Holds(sensor, sensor.GetTargetTrackerComponent(), player) {
        return sensor;
      }
    }
    return null;
  }

  private static func Holds(body: ref<GameObject>, tracker: ref<TargetTrackerComponent>, player: ref<PlayerPuppet>) -> Bool {
    if !IsDefined(tracker) {
      return false;
    }
    for threat in tracker.GetHostileThreats(false) {
      if threat.entity == player {
        return true;
      }
    }
    return false;
  }
}
