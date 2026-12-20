// A V's ground slam, chain lightning and cyberware explosion on the others'
// games (docs/architecture/combat-coverage.md, "A V's abilities on its
// puppet"; research coop-perks.md §5.2, §5.3).
//
// The V's own game runs each one as in single player: its waves and arcs
// hit the NPCs there (proxies' hits go to their owners as strikes, the
// other V's puppet's as friendly fire says). What it did is sent as a Cue
// (Slam, ChainLightning, CyberwareExplosion), and every other game replays
// the same attack from the V's puppet, as a thrown object's copy explodes
// there (Throws.reds): the game's own wave, arc, flash and sound, from the
// attack records the V's game used (offline, 2.51's TweakDB: GroundSlamFar
// and GroundSlamNear play the effect superheroLanding, ChainLightning
// weaponShoot/chain_lightning, CyberwareExplosion explosions). Its hits are
// a puppet's, dropped on every game (Outcomes.reds IsRemoteComputed): the
// V's game dealt them already.
//
// The hooks run where the engine calls them (a player state machine's
// state, an effector): they only read and call TandemPresence.SendCue, a
// native that only queues.

public abstract class TandemAbilityCues {
  // Slam's arg: how far its wave reaches, 0..1 of its longest
  // (proto::kSlamSteps 100).
  public static func SlamArg(reach: Float) -> Int32 {
    return Cast<Int32>(ClampF(reach, 0.0, 1.0) * 100.0 + 0.5);
  }

  // Another player's ability cue (proto::CueKind 5..7), on its puppet
  // (Presence.reds DrawCues).
  public static func Play(game: GameInstance, body: ref<GameObject>, heard: ref<TandemHeardPuppet>, kind: Int32, arg: Int32, at: Vector4, now: Float) -> Void {
    if kind == 5 {
      TandemAbilityCues.Slam(body, heard, Cast<Float>(arg) / 100.0, at);
    } else if kind == 6 {
      TandemAbilityCues.Chain(body, heard, arg, at, now);
    } else if kind == 7 {
      TandemAbilityCues.Explosion(game, body, heard, at);
    }
  }

  // An attack of the puppet's: its hits dropped everywhere.
  private static func Attack(body: ref<GameObject>, record: TweakDBID) -> ref<Attack_GameEffect> {
    let context: AttackInitContext;
    context.record = TweakDBInterface.GetAttackRecord(record);
    context.instigator = body;
    context.source = body;
    return IAttack.Create(context) as Attack_GameEffect;
  }

  // The ground slam's two waves, as SuperheroLandEvents spawns them
  // (SpawmGroundSlamAoEAttack: its state's defaults, propagation 15 m/s,
  // 0.3 m high), from where the V's wave started.
  private static func Slam(body: ref<GameObject>, heard: ref<TandemHeardPuppet>, reach: Float, at: Vector4) -> Void {
    let played = TandemAbilityCues.Wave(body, t"Attacks.GroundSlamFar", reach, at);
    played = TandemAbilityCues.Wave(body, t"Attacks.GroundSlamNear", reach, at) && played;
    heard.slams += 1;
    let line = s"abilities: player \(heard.player)'s ground slam played on its puppet (reach \(reach), \(played ? "both waves" : "no attack record"))";
    if heard.slams == 1 || heard.slams % 20 == 0 {
      TandemNative.Log(line);
    } else {
      TandemNative.LogDebug(line);
    }
  }

  private static func Wave(body: ref<GameObject>, record: TweakDBID, reach: Float, at: Vector4) -> Bool {
    let attack = TandemAbilityCues.Attack(body, record);
    let attackRecord = TweakDBInterface.GetAttackRecord(record);
    if !IsDefined(attack) || !IsDefined(attackRecord) {
      return false;
    }
    let statMods: array<ref<gameStatModifierData>>;
    attack.GetStatModList(statMods);
    let effect = attack.PrepareAttack(body);
    let radius = attackRecord.Range();
    radius = (TweakDBInterface.GetFloat(record + t".maxRange", radius) - radius) * reach + radius;
    let data = effect.GetSharedData();
    let defs = GetAllBlackboardDefs().EffectSharedData;
    EffectData.SetFloat(data, defs.duration, radius / 15.0);
    EffectData.SetFloat(data, defs.range, radius);
    EffectData.SetFloat(data, defs.radius, radius);
    EffectData.SetFloat(data, defs.height, 0.3);
    EffectData.SetFloat(data, defs.charge, reach);
    EffectData.SetVector(data, defs.position, at);
    EffectData.SetVariant(data, defs.attack, ToVariant(attack));
    EffectData.SetVariant(data, defs.attackStatModList, ToVariant(statMods));
    attack.StartAttack();
    return true;
  }

  // Chain lightning: its start (where the struck NPC was hit), then an arc
  // to each NPC it jumps on to, as SendEffectAndDamageToEnemies runs it
  // (from half a metre towards that NPC, to its chest). A link with no start
  // in the last second is not drawn.
  private static func Chain(body: ref<GameObject>, heard: ref<TandemHeardPuppet>, arg: Int32, at: Vector4, now: Float) -> Void {
    if arg == 0 {
      heard.chainFrom = at;
      heard.chainAt = now;
      return;
    }
    if now - heard.chainAt > 1.0 || now < heard.chainAt {
      TandemNative.LogDebug(s"abilities: player \(heard.player)'s chain lightning link with no start just before: not drawn");
      return;
    }
    let attack = TandemAbilityCues.Attack(body, t"Attacks.ChainLightning");
    if !IsDefined(attack) {
      return;
    }
    let from = heard.chainFrom + Vector4.Normalize(at - heard.chainFrom) * 0.5;
    let way = at - from;
    let effect = attack.PrepareAttack(body);
    let data = effect.GetSharedData();
    let defs = GetAllBlackboardDefs().EffectSharedData;
    EffectData.SetVector(data, defs.position, from);
    EffectData.SetVector(data, defs.forward, Vector4.Normalize(way));
    EffectData.SetFloat(data, defs.range, Vector4.Length(way));
    EffectData.SetVector(data, defs.raycastEnd, at);
    effect.Run();
    heard.chains += 1;
    let line = s"abilities: player \(heard.player)'s chain lightning drawn from its strike to (\(at.X) \(at.Y) \(at.Z)) (\(heard.chains) so far)";
    if heard.chains == 1 || heard.chains % 20 == 0 {
      TandemNative.Log(line);
    } else {
      TandemNative.LogDebug(line);
    }
  }

  // The cyberware explosion, as InitiateCyberwareExplosionEffector sets it
  // off on V: its blast (at the base radius: its hits are dropped, its look
  // is the effect's), the shockwave's sound and the body's own
  // cyberware_explosion effect.
  private static func Explosion(game: GameInstance, body: ref<GameObject>, heard: ref<TandemHeardPuppet>, at: Vector4) -> Void {
    let attack = TandemAbilityCues.Attack(body, t"Attacks.CyberwareExplosion");
    if IsDefined(attack) {
      let statMods: array<ref<gameStatModifierData>>;
      attack.GetStatModList(statMods);
      let effect = attack.PrepareAttack(body);
      let radius = TDB.GetFloat(t"weapons.E3_grenade.damageRadius");
      let data = effect.GetSharedData();
      let defs = GetAllBlackboardDefs().EffectSharedData;
      EffectData.SetFloat(data, defs.range, radius);
      EffectData.SetFloat(data, defs.radius, radius);
      EffectData.SetVector(data, defs.position, at);
      EffectData.SetVariant(data, defs.attack, ToVariant(attack));
      EffectData.SetVariant(data, defs.attackStatModList, ToVariant(statMods));
      attack.StartAttack();
    }
    GameInstance.GetAudioSystem(game).PlayShockwave(n"explosion", at);
    GameObjectEffectHelper.StartEffectEvent(body, n"cyberware_explosion", false);
    heard.explosions += 1;
    TandemNative.Log(s"abilities: player \(heard.player)'s cyberware explosion played on its puppet (\(heard.explosions) so far; its blast \(IsDefined(attack)))");
  }
}

// Our V's ground slam (a superhero landing, Berserk's): its far wave is
// said (one cue a slam), where it starts and how far it reaches.
// job thread safe: a player state machine's state (the puppets' update
// jobs); it reads its arguments and calls a native that only queues.
@wrapMethod(SuperheroLandEvents)
protected final func SpawmGroundSlamAoEAttack(scriptInterface: ref<StateGameScriptInterface>, record: TweakDBID, propagationRate: Float, rangeModifier: Float, height: Float, positionOffset: Vector4) -> Void {
  wrappedMethod(scriptInterface, record, propagationRate, rangeModifier, height, positionOffset);
  if record == t"Attacks.GroundSlamFar" && TandemNative.IsStarted() && IsDefined(scriptInterface.executionOwner as PlayerPuppet) {
    TandemPresence.SendCue(5, TandemAbilityCues.SlamArg(rangeModifier), scriptInterface.executionOwner.GetWorldPosition() + positionOffset);
  }
}

// Our V's cyberware explosion (ActionOn runs this too): where it went off.
// job thread safe: an effector's action; it reads its owner's position and
// calls a native that only queues.
@wrapMethod(InitiateCyberwareExplosionEffector)
protected func RepeatedAction(owner: ref<GameObject>) -> Void {
  wrappedMethod(owner);
  if TandemNative.IsStarted() && IsDefined(owner as PlayerPuppet) {
    TandemPresence.SendCue(7, 0, owner.GetWorldPosition());
  }
}

// Our V's chain lightning jumps on to one more NPC (once for each): the
// strike it started from, then that NPC's chest.
// job thread safe: the effector's delayed task; it reads the hit and the
// NPC's place and calls a native that only queues.
@wrapMethod(TriggerAttackOnNearbyEnemiesEffector)
private final const func SendHitEvent(hitevent: ref<gameHitEvent>, enemy: ref<ScriptedPuppet>, enemyHitWorldPosition: Vector4) -> Void {
  wrappedMethod(hitevent, enemy, enemyHitWorldPosition);
  if TandemNative.IsStarted() && IsDefined(this.m_owner as PlayerPuppet) && IsDefined(hitevent) {
    TandemPresence.SendCue(6, 0, hitevent.hitPosition);
    TandemPresence.SendCue(6, 1, enemyHitWorldPosition);
  }
}
