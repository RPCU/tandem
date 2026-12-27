// Hit outcomes (docs/architecture/combat.md, "Game rules hold for every hit"): a hit
// carries its whole outcome, not just health, and each part of it is decided
// by one game only.
//
// Guest: our hit on a proxy is measured as before (Combat.reds DealDamages)
// and kept until its pipeline ends, where the poise it took is known
// (DamageSystem.PostProcess drains it for player attackers); then it goes to
// the host as a strike: health, poise, the rules that bound it (non-lethal,
// leave 1 HP, the attack's minimum health), the attack and the hit shape it
// landed on.
//
// Host: a strike becomes a hit of the guest's puppet on the real NPC, run
// through our damage pipeline for what the NPC does about it (its hit
// reaction by body part, weak spot and strength, wounds and dismemberment,
// sounds, the damage history that names its killer and knocks it out
// instead of killing when the hit was non-lethal), with every stage that
// would compute damage again skipped (the wraps at the end): the pools take
// exactly what the guest's game computed (TandemFight.StrikeLoss).
//
// Both ways: what the host's NPC lost (limbs, poise, consciousness) shows on
// every proxy; the session plays at the host's difficulty; an area effect
// (an explosion, a grenade) is computed on the attacker's game only, each
// NPC's share sent as a strike and each other V's as an AreaHit to that V's
// game; a proxy never deals damage on a guest, a guest's puppet none on the
// host (its game computed it already).

public class TandemStrike {
  public let npc: Uint32;
  public let player: Uint32;
  public let damage: Float;
  public let poise: Float;
  public let minHealth: Float;
  public let flags: Int32;
  public let attackType: Int32;
  public let zone: Int32;
  public let part: Int32;
  public let shape: Int32;
  public let attack: TweakDBID;
  public let position: Vector4;
  public let direction: Vector4;
  // It killed (ApplyPools): the body was alive before it.
  public let killed: Bool;
  // Guest: the proxy's poise (points) when the hit's pipeline began.
  public let poiseBefore: Float;
  // Host: the guest's puppet, whose hit this is (or, for an NPC's strike,
  // our body of that NPC: its proxy here, or ours).
  public let instigator: wref<GameObject>;
  // An NPC's strike (flags proto::kStrikeByNpc): the striking NPC (0: one
  // with no session id); a vehicle's: its driver. Combat.md, "Hits between
  // NPCs".
  public let attacker: Uint32;
  // A device's (kStrikeByDevice): its entity; a vehicle's
  // (kStrikeByVehicle): its TrafficId.
  public let source: Uint64;
  // Owner: our copy of that device or vehicle (the hit's source).
  public let sourceBody: wref<GameObject>;
}

// A hit's strike, kept on the hit itself: ours on a proxy, measured in its
// pipeline until the pipeline ends (player 0); another player's on an NPC
// we run, set by the tick before it queues the hit (the queue publishes it
// to the pipeline). The hit queue's pipelines run in a parallel job,
// several hits at once on as many threads, each hit on one (research
// engine/combat.md §13.227): no array two of them change.
@addField(gameHitEvent)
public let tandemStrike: ref<TandemStrike>;

public class TandemOutcomes {
  private let m_game: GameInstance;
  // Host: the difficulty last sent (-1 none), when we last looked.
  private let m_sentLevel: Int32;
  private let m_lastLevelCheck: Float;
  // Guest: our own difficulty, while the host's is on.
  private let m_ownLevel: gameDifficulty;
  private let m_haveOwn: Bool;
  // Guest: a host wound being put on a proxy (not to be suppressed).
  private let m_replaying: Bool;
  // Proxies (session NPC ids) with an owner's cut their body has not had
  // yet (ShowWounds).
  private let m_woundsWaiting: array<Uint32>;
  // Host: one-punch slow motions on their way to our V for guests' punches
  // (Relic), until when.
  private let m_slowMoDrops: Int32;
  private let m_slowMoDropUntil: Float;
  // Host: the rules last sent ("" none). Thrown objects (Throws.reds).
  private let m_sentRules: String;
  // What enemies' hits on our V are multiplied by now (EnemyDamage.reds
  // reads it on the hits' job threads: one number, written by the tick; 0:
  // not known yet), and when we last looked.
  private let m_enemyDamage: Float;
  private let m_lastDamageCheck: Float;
  // Friendly fire, as our V's gun last went by it (PartnerFire.reds).
  private let m_partnerFire: Bool;
  private let m_throws: ref<TandemThrows>;

  // In a session only (null outside: single player is left alone).
  public static func Of(game: GameInstance) -> ref<TandemOutcomes> {
    let system = TandemCombat.System(game);
    return IsDefined(system) && system.You() != 0u ? system.Outcomes() : null;
  }

  public func Start(game: GameInstance) -> Void {
    this.m_game = game;
    this.m_enemyDamage = 1.0;
    this.m_sentLevel = -1;
    this.m_sentRules = "";
    this.m_throws = new TandemThrows();
    this.m_throws.Start(game);
  }

  public func Throws() -> ref<TandemThrows> {
    return this.m_throws;
  }

  // Every frame in a session (TandemNpcs.Tick).
  public func Tick(now: Float, you: Uint32, npcs: ref<TandemNpcs>) -> Void {
    if TandemNative.IsHost() {
      if now - this.m_lastLevelCheck >= 2.0 {
        this.m_lastLevelCheck = now;
        let level = EnumInt(GameInstance.GetStatsDataSystem(this.m_game).GetDifficulty());
        if level != this.m_sentLevel {
          this.m_sentLevel = level;
          TandemFight.SendDifficulty(level);
          TandemNative.Log(s"outcomes: the session plays at our difficulty \(level)");
        }
        // The session's rules, tandem.ini's (RulesOf, plugin/src/config.cpp).
        let rules = TandemFight.ConfiguredRules();
        if NotEquals(rules, this.m_sentRules) {
          this.m_sentRules = rules;
          TandemFight.SendRules();
          TandemNative.Log(s"outcomes: the session's rules: \(rules)");
        }
      }
    }
    this.FollowEnemyDamage(now);
    this.m_partnerFire = TandemPartnerFire.Follow(this.m_game, this.m_partnerFire);
    this.Throws().Tick();
    for event in TandemFight.TakeEvents() {
      switch event.kind {
        case 1:
          this.TakeStrike(event, npcs);
          break;
        case 2:
          this.Wound(event, you, npcs, now);
          break;
        case 3:
          npcs.SetPoise(event.npc, event.poise);
          break;
        case 4:
          this.FollowDifficulty(event.level);
          break;
        case 5:
          this.TakeAreaHit(event, npcs);
          break;
        case 6:
          this.Throws().Arrive(event);
          break;
        case 7:
          this.Throws().Ended(event);
          break;
        case 8:
          TandemNative.Log(s"outcomes: the host's rules: \(TandemFight.RulesText())");
          break;
        case 9:
          this.TakeDefended(event, npcs);
          break;
        case 10:
          npcs.Levels().OnSession(event.level, Cast<Int32>(event.player));
          break;
        case 11:
          // Its owner's word on its level and maximum health (any game,
          // regions.md): on our proxy of it; one we run has ours already.
          if !npcs.Owns(event.npc) {
            npcs.SetLevel(event.npc, event.damage, event.poise);
          }
          break;
        case 12:
          npcs.SetScale(event.npc, Cast<Int32>(event.player));
          break;
        case 13:
          this.Throws().OnPath(event);
          break;
        case 14:
          TandemWeakSpots.Take(this.m_game, event, npcs);
          break;
        case 15:
          TandemHacks.Traced(this.m_game, event.npc, event.player, npcs);
          break;
        case 16:
          // Another game's boss's scripted state (Bosses.reds).
          npcs.Bosses().Take(event, npcs);
          break;
        case 17:
          // A proxy's NPC's scripted kill of our V (Bosses.reds).
          npcs.Bosses().Killed(event, npcs);
          break;
        case 18:
          // Its owner's word on its rarity (any game): on our proxy of it.
          if !npcs.Owns(event.npc) {
            npcs.SetRarity(event.npc, event.level, event.damage, event.poise);
          }
          break;
        case 19:
          // Its owner's word on whose hit left it defeated (Npcs.reds).
          if !npcs.Owns(event.npc) {
            npcs.DefeatCredit(event.npc, event.player);
          }
          break;
        case 20:
          TandemHacks.Done(this.m_game, event.npc, event.player, npcs);
          break;
        default:
          break;
      }
    }
    if ArraySize(this.m_woundsWaiting) > 0 {
      this.ShowWaitingWounds(now, npcs);
    }
  }

  // What an enemy's hit on our V is multiplied by (EnemyDamage.reds).
  public func EnemyDamage() -> Float {
    return this.m_enemyDamage > 0.0 ? this.m_enemyDamage : 1.0;
  }

  // The rule and the players as they are now, four times a second: a change
  // the host makes counts from the next hit; the others gone, x1.0.
  private func FollowEnemyDamage(now: Float) -> Void {
    if now - this.m_lastDamageCheck < 0.25 && now >= this.m_lastDamageCheck {
      return;
    }
    this.m_lastDamageCheck = now;
    let status = TandemNative.SessionStatus();
    let times = TandemProgress.EnemyDamage(status.players);
    if times != this.EnemyDamage() {
      TandemNative.Log(s"outcomes: enemies' hits on our V: x\(FloatToStringPrec(times, 2)) (\(status.players) players)");
      this.m_enemyDamage = times;
    }
  }

  // Guest: the host's difficulty is on (ours waits): no save may carry it
  // (TandemSystem.IsSavingLocked).
  public func FollowsHost() -> Bool {
    return this.m_haveOwn;
  }

  // test reset: the difficulty and the rules are sent and said again, the
  // throws' once-only lines too (scenarios read them, a session keeps them).
  public func ResayForTests() -> Void {
    this.m_sentLevel = -1;
    this.m_sentRules = "";
    if IsDefined(this.m_throws) {
      this.m_throws.ResayForTests();
    }
  }

  // The session is over: our own difficulty back.
  public func End() -> Void {
    if this.m_haveOwn {
      GameInstance.GetStatsDataSystem(this.m_game).SetDifficulty(this.m_ownLevel);
      TandemNative.Log(s"outcomes: our own difficulty \(EnumInt(this.m_ownLevel)) back");
      this.m_haveOwn = false;
    }
    this.m_sentLevel = -1;
    this.m_sentRules = "";
    this.m_enemyDamage = 1.0;
    if IsDefined(this.m_throws) {
      this.m_throws.End();
    }
  }

  // ---- difficulty (coop-perks.md §2.8) ----

  // Guest: the host's difficulty, for everything our game scales by it
  // (one-shot protection, explosions' fixed share, grenades: the target's
  // side of the hits the host forwards; NPC damage itself is scaled on the
  // host, the attacker's side).
  private func FollowDifficulty(level: Int32) -> Void {
    let stats = GameInstance.GetStatsDataSystem(this.m_game);
    let current = stats.GetDifficulty();
    if EnumInt(current) == level {
      return;
    }
    if !this.m_haveOwn {
      this.m_ownLevel = current;
      this.m_haveOwn = true;
    }
    stats.SetDifficulty(IntEnum<gameDifficulty>(level));
    TandemNative.Log(s"outcomes: the host's difficulty \(level) (ours \(EnumInt(this.m_ownLevel)) until we leave)");
  }

  // ---- guest: our strikes ----

  public static func StrikeFlags(hitEvent: ref<gameHitEvent>, damage: Float, health: Float) -> Int32 {
    let data = hitEvent.attackData;
    let flags = 0;
    if data.HasFlag(hitFlag.WeakspotHit) {
      flags += 1;
    }
    if data.HasFlag(hitFlag.CriticalHit) {
      flags += 2;
    }
    if AttackData.IsMelee(data.GetAttackType()) {
      flags += 4;
    }
    if data.HasFlag(hitFlag.Nonlethal) {
      flags += 16;
    }
    // ApplyDamageSingle caps a finisher-grace or bleeding-perk hit at the
    // proxy's health - 1 (it is no killing blow then).
    if !data.HasFlag(hitFlag.WasKillingBlow) && health > 1.0 && damage > 0.0 && damage >= health - 1.001 {
      flags += 32;
    }
    if data.HasFlag(hitFlag.WasKillingBlow) {
      flags += 64;
    }
    if data.HasFlag(hitFlag.Headshot) {
      flags += 128;
    }
    if data.HasFlag(hitFlag.ForceDismember) {
      flags += 256;
    }
    // proto::kStrikeLeftHand: with the weapon in our V's left hand (dual
    // wielding): the NPC's owner makes it a hit of our puppet's left weapon.
    if TandemWeapons.ByLeftHand(data.GetInstigator(), hitEvent) {
      flags += 512;
    }
    return flags;
  }

  // Our hit on proxy `npc`, measured: kept until its pipeline ends; our
  // V's, or our NPC `attacker`'s (flags with proto::kStrikeByNpc).
  public func Measured(hitEvent: ref<gameHitEvent>, npc: Uint32, damage: Float, flags: Int32, attacker: Uint32, source: Uint64) -> Void {
    let strike = new TandemStrike();
    strike.npc = npc;
    strike.attacker = attacker;
    strike.source = source;
    strike.damage = damage;
    strike.flags = flags;
    strike.minHealth = hitEvent.attackData.GetMinimumHealthPercent();
    strike.attackType = EnumInt(hitEvent.attackData.GetAttackType());
    strike.zone = 255;
    strike.part = -1;
    strike.shape = -1;
    if ArraySize(hitEvent.hitRepresentationResult.hitShapes) > 0 {
      let data = hitEvent.hitRepresentationResult.hitShapes[0].userData as HitShapeUserDataBase;
      if IsDefined(data) {
        strike.zone = EnumInt(data.m_hitReactionZone);
        strike.part = EnumInt(data.m_dismembermentPart);
        strike.shape = EnumInt(data.m_hitShapeType);
      }
    }
    let definition = hitEvent.attackData.GetAttackDefinition();
    if IsDefined(definition) && IsDefined(definition.GetRecord()) {
      strike.attack = definition.GetRecord().GetID();
    }
    strike.position = hitEvent.hitPosition;
    strike.direction = hitEvent.hitDirection;
    strike.poiseBefore = -1.0;
    let had = hitEvent.tandemStrike;
    if IsDefined(had) {
      // Measured twice (an instant kill after its damage): one strike.
      strike.poiseBefore = had.poiseBefore;
      strike.flags = strike.flags | had.flags;
    }
    hitEvent.tandemStrike = strike;
  }

  // A hit on a proxy enters its pipeline: its poise now.
  public func Began(hitEvent: ref<gameHitEvent>) -> Float {
    return GameInstance.GetStatPoolsSystem(this.m_game).GetStatPoolValue(Cast<StatsObjectID>(hitEvent.target.GetEntityID()), gamedataStatPoolType.Poise, false);
  }

  // Its pipeline ended: the poise it took, and off it goes.
  public func Ended(hitEvent: ref<gameHitEvent>, poiseBefore: Float) -> Void {
    let strike = hitEvent.tandemStrike;
    if !IsDefined(strike) {
      this.SayUnmeasured(hitEvent);
      return;
    }
    if strike.player != 0u {
      return;
    }
    let after =GameInstance.GetStatPoolsSystem(this.m_game).GetStatPoolValue(Cast<StatsObjectID>(hitEvent.target.GetEntityID()), gamedataStatPoolType.Poise, false);
    this.SendStrike(strike, MaxF(poiseBefore - after, 0.0));
    hitEvent.tandemStrike = null;
  }

  // A pipeline ended on a hit that was no proxy's as it began (its proxy
  // came while it ran), with a strike of ours measured in it: sent as it
  // is, with no poise, as the next frames' sweep of strikes left behind
  // did when strikes were kept in arrays.
  public func Unended(hitEvent: ref<gameHitEvent>) -> Void {
    let strike = hitEvent.tandemStrike;
    if IsDefined(strike) && strike.player == 0u {
      this.SendStrike(strike, 0.0);
      hitEvent.tandemStrike = null;
    }
  }

  // (probe) Our V's hit on a proxy that ended with nothing for the host:
  // why. Gorilla arms' charged blows never came here (arms-guest b30, b32,
  // 2026-12-05): swung out of their reach (combat.md §13.201).
  private func SayUnmeasured(hitEvent: ref<gameHitEvent>) -> Void {
    let data = hitEvent.attackData;
    let player = GetPlayer(this.m_game);
    if !IsDefined(data) || !IsDefined(player) || data.GetInstigator() != player {
      return;
    }
    let body = hitEvent.target as ScriptedPuppet;
    let record = data.GetAttackDefinition().GetRecord();
    TandemNative.LogDebug(s"outcomes: our hit on proxy \(TandemCombat.ProxyNpc(this.m_game, hitEvent.target)) sent nothing: type \(EnumInt(data.GetAttackType())), attack \(IsDefined(record) ? TandemNames.Of(record.GetID()) : "none"), \(hitEvent.attackComputed.GetTotalAttackValue(gamedataStatPoolType.Health)) damage left, dead \(IsDefined(body) && body.IsDead()), blocked \(data.HasFlag(hitFlag.WasBlocked)), deflected \(data.HasFlag(hitFlag.WasDeflected)), dodged \(data.HasFlag(hitFlag.WasDodged) || data.HasFlag(hitFlag.WasEvaded)), no damage \(data.HasFlag(hitFlag.DealNoDamage)) (by \(TandemCombat.FlagSource(data, hitFlag.DealNoDamage))), immortal \(data.HasFlag(hitFlag.ImmortalTarget))");
  }

  private func SendStrike(strike: ref<TandemStrike>, poise: Float) -> Void {
    TandemFight.SendStrike(strike.npc, strike.damage, poise, strike.minHealth, strike.flags, strike.attackType, strike.zone, strike.part, strike.shape, strike.attack, strike.position, strike.direction, strike.attacker, strike.source);
    TandemNative.LogDebug(s"outcomes: strike on proxy \(strike.npc)\((strike.flags & 7168) != 0 ? s" by our \(TandemOutcomes.StrikerText(strike))" : ""): \(strike.damage) health, \(poise) poise, flags \(strike.flags), zone \(strike.zone), part \(strike.part), attack \(TandemNames.Of(strike.attack))");
  }

  // ---- host: guests' strikes on our NPCs ----

  // Another player's strike on an NPC we run (not one of ours on a proxy).
  public func IsStrike(hitEvent: ref<gameHitEvent>) -> Bool {
    let strike = IsDefined(hitEvent) ? hitEvent.tandemStrike : null;
    return IsDefined(strike) && strike.player != 0u;
  }

  // Its pipeline ended (the hit's own job: only the hit is changed).
  public func Forget(hitEvent: ref<gameHitEvent>) -> Void {
    if this.IsStrike(hitEvent) {
      hitEvent.tandemStrike = null;
    }
  }

  // script logic: a chain of guards, each another rule's answer (a child, the
  // scene's and the duel's refusals), around one engine call
  private func TakeStrike(event: TandemFightEvent, npcs: ref<TandemNpcs>) -> Void {
    let body = GameInstance.FindEntityByID(this.m_game, npcs.EntityOfNpc(event.npc)) as ScriptedPuppet;
    if !IsDefined(body) || body.IsDead() {
      TandemNative.Log(s"outcomes: player \(event.player)'s strike on \(event.npc): no live NPC");
      return;
    }
    if TandemOutcomes.IsChild(body) {
      TandemNative.LogDebug(s"outcomes: player \(event.player)'s strike on \(event.npc) dropped: a child");
      return;
    }
    if (event.flags & 7168) != 0 {
      this.TakeNpcStrike(event, body, npcs);
      return;
    }
    // Host: a guest's hit on an actor of our V's scene is refused while the
    // scene lasts (Restrictions.reds: a backstop to the guest's own holds).
    let story = TandemStorySystem.Get(this.m_game);
    if IsDefined(story) && IsDefined(story.Restrictions())
      && story.Restrictions().RefusesHit(body, event.npc, event.player, "a strike") {
      return;
    }
    // A fist fight's opponent takes hits from who is in the fight only
    // (Contests.reds).
    let contests = TandemContests.Of(this.m_game);
    if IsDefined(contests) && contests.Refuses(body, event.npc, event.player, TandemNative.You()) {
      contests.Dropped(event.npc, event.player, TandemNative.You());
      return;
    }
    npcs.NoteHitBy(event.npc, event.player);
    let strike = new TandemStrike();
    strike.npc = event.npc;
    strike.player = event.player;
    strike.damage = event.damage;
    strike.poise = event.poise;
    strike.minHealth = event.minHealth;
    strike.flags = event.flags;
    strike.attackType = event.attackType;
    strike.zone = event.zone;
    strike.part = event.part;
    strike.shape = event.shape;
    strike.attack = event.attack;
    strike.position = Vector4(event.x, event.y, event.z, 1.0);
    strike.direction = Vector4(event.dx, event.dy, event.dz, 0.0);
    strike.instigator = TandemNpcs.PuppetOf(this.m_game, event.player);
    strike.sourceBody = strike.instigator;
    if !IsDefined(strike.instigator) {
      // No puppet to hit from (not spawned yet): the pools only, and none
      // for an NPC our game cannot hurt now. The pipeline's own check
      // (InvulnerabilityCheck: the Invulnerable god mode, the IsInvulnerable
      // stat) never runs without a hit, and ApplyPools knows the Immortal
      // floor only: a quest's invulnerable NPC took the strike and died of a
      // lethal one.
      if TandemOutcomes.Invulnerable(body) {
        TandemNative.Log(s"outcomes: player \(event.player)'s strike on \(event.npc) deals no damage here (invulnerable, and no puppet of theirs to hit from)");
        return;
      }
      this.PoolsOnly(body, strike);
      return;
    }
    let hit = this.StrikeHit(body, strike);
    hit.tandemStrike = strike;
    GameInstance.GetDamageSystem(this.m_game).QueueHitEvent(hit, body);
    // A hostile NPC turns on whoever hit it (Reactions.reds).
    TandemReactions.OnGuestHit(body, strike.instigator);
  }

  // Our body of another game's striker (TakeNpcStrike, an effect it put:
  // Npcs.reds): its NPC (its proxy here; ours, if it came to us since), our
  // copy of its device (a placed one's entity is the same everywhere), or
  // our copy of its vehicle, driven by its NPC when it has one. by:
  // proto::kStrikeBy* bits. Null: none here.
  public static func StrikerBody(game: GameInstance, npcs: ref<TandemNpcs>, by: Int32, attacker: Uint32, source: Uint64) -> ref<GameObject> {
    if attacker != 0u {
      let npc = GameInstance.FindEntityByID(game, npcs.EntityOfNpc(attacker)) as GameObject;
      if IsDefined(npc) {
        return npc;
      }
    }
    return TandemOutcomes.SourceBody(game, by, source);
  }

  // Our copy of the device or the vehicle a striker named (null: none).
  public static func SourceBody(game: GameInstance, by: Int32, source: Uint64) -> ref<GameObject> {
    if source == 0ul {
      return null;
    }
    if (by & 2048) != 0 {
      return GameInstance.FindEntityByID(game, EntityID.FromHash(source)) as GameObject;
    }
    let traffic = TandemTraffic.Of(game);
    return (by & 4096) != 0 && IsDefined(traffic) ? GameInstance.FindEntityByID(game, traffic.BodyOf(Cast<Uint32>(source))) as GameObject : null;
  }

  // Another game's NPC, device or vehicle struck one we run (combat.md,
  // "Hits between NPCs"): a hit of our body of that striker (StrikerBody)
  // on ours, through our pipeline as a player's strike goes, so the NPC
  // reacts, its threat turns on that NPC, and its killer (damage history,
  // Kill) is that striker: no player's kill, no XP (NoteHitBy 0).
  private func TakeNpcStrike(event: TandemFightEvent, body: ref<ScriptedPuppet>, npcs: ref<TandemNpcs>) -> Void {
    let attacker = TandemOutcomes.StrikerBody(this.m_game, npcs, event.flags, event.attacker, event.source);
    let story = TandemStorySystem.Get(this.m_game);
    if IsDefined(story) && IsDefined(story.Restrictions())
      && story.Restrictions().RefusesHit(body, event.npc, event.player, "an NPC's strike") {
      return;
    }
    // A fist fight's opponent takes no NPC's hit (Contests.reds).
    if TandemContests.InFight(body) {
      TandemNative.Log(s"outcomes: player \(event.player)'s striker's strike on \(event.npc) dropped: a fist fight's");
      return;
    }
    npcs.NoteHitBy(event.npc, 0u);
    let strike = new TandemStrike();
    strike.npc = event.npc;
    strike.player = event.player;
    strike.attacker = event.attacker;
    strike.source = event.source;
    let sourceBody = TandemOutcomes.SourceBody(this.m_game, event.flags, event.source);
    strike.sourceBody = IsDefined(sourceBody) ? sourceBody : attacker;
    strike.damage = event.damage;
    strike.poise = event.poise;
    strike.minHealth = event.minHealth;
    strike.flags = event.flags;
    strike.attackType = event.attackType;
    strike.zone = event.zone;
    strike.part = event.part;
    strike.shape = event.shape;
    strike.attack = event.attack;
    strike.position = Vector4(event.x, event.y, event.z, 1.0);
    strike.direction = Vector4(event.dx, event.dy, event.dz, 0.0);
    strike.instigator = attacker;
    TandemNative.Log(s"outcomes: npc \(event.npc) struck by \(TandemOutcomes.StrikerText(strike)): \(FloatToStringPrec(event.damage, 1)) health\(IsDefined(attacker) ? "" : " (no body of it here: the pools only)")");
    if !IsDefined(attacker) {
      if TandemOutcomes.Invulnerable(body) {
        return;
      }
      this.PoolsOnly(body, strike);
      return;
    }
    let hit = this.StrikeHit(body, strike);
    hit.tandemStrike = strike;
    GameInstance.GetDamageSystem(this.m_game).QueueHitEvent(hit, body);
    // It turns on the NPC that hit it, as on its own NPC's hit.
    if !body.IsCharacterCivilian() && Equals(GameObject.GetAttitudeBetween(body, attacker), EAIAttitude.AIA_Hostile) {
      TargetTrackingExtension.InjectThreat(body, attacker);
    }
  }

  // A child of the crowd: the game never hurts one. V's gun lowers at one,
  // a driving V's game takes them off the street
  // (DespawnChildCommunityWhenPlayerInVehicle), and their bodies have no hit,
  // death or ragdoll animation (research npcs.md §13.526). A partner's car, or
  // its NPC's bullet, met our copy of one all the same: its strike killed it,
  // and it stayed there dead on its feet. Nothing from another game hurts one.
  public static func IsChild(body: ref<ScriptedPuppet>) -> Bool {
    let record = IsDefined(body) ? TweakDBInterface.GetCharacterRecord(body.GetRecordID()) : null;
    return IsDefined(record) && record.IsChild() || IsDefined(body) && body.IsCharacterChildren();
  }

  // Vanilla never kills this NPC by a hit before it lies defeated
  // (HitReactionComponent.CanDieCondition, final.reds (2.51):172859): a boss
  // or a MaxTac unit not defeated yet, a fist fight's opponent or attacker.
  public static func DefeatFirst(body: ref<ScriptedPuppet>, instigator: wref<GameObject>) -> Bool {
    if TandemContests.InFight(body) || (IsDefined(instigator) && TandemContests.InFight(instigator)) {
      return true;
    }
    let npc = body as NPCPuppet;
    let ranked = body.IsBoss() || (IsDefined(npc) && Equals(npc.GetNPCRarity(), gamedataNPCRarity.MaxTac));
    return ranked && !ScriptedPuppet.IsDefeated(body);
  }

  // Our game deals this NPC no damage at all now, as the damage pipeline
  // reads it for a hit (DamageSystem.InvulnerabilityCheck, final.reds
  // (2.51):175813: the Invulnerable god mode, the IsInvulnerable stat).
  public static func Invulnerable(body: ref<ScriptedPuppet>) -> Bool {
    let game = body.GetGame();
    if GameInstance.GetGodModeSystem(game).HasGodMode(body.GetEntityID(), gameGodModeType.Invulnerable) {
      return true;
    }
    return GameInstance.GetStatsSystem(game).GetStatValue(Cast<StatsObjectID>(body.GetEntityID()), gamedataStatType.IsInvulnerable) > 0.0;
  }

  // The weapon a strike was made with, on the striker's puppet: the one in
  // its left hand for a dual wielding V's off hand (proto::kStrikeLeftHand),
  // if the puppet holds one there; else the active one.
  public static func StrikeWeapon(instigator: wref<GameObject>, flags: Int32) -> wref<WeaponObject> {
    if !IsDefined(instigator) {
      return null;
    }
    let weapon: wref<WeaponObject>;
    if (flags & 512) != 0 {
      weapon = ScriptedPuppet.GetWeaponLeft(instigator);
    }
    if !IsDefined(weapon) {
      weapon = GameObject.GetActiveWeapon(instigator);
    }
    return weapon;
  }

  // "player 2", "npc 33554433 of player 2" (an NPC's strike), "device
  // 1234 of player 2", "vehicle 33554437 of player 2", for the log.
  public static func StrikerText(strike: ref<TandemStrike>) -> String {
    if (strike.flags & 2048) != 0 {
      return s"device \(strike.source) of player \(strike.player)";
    }
    if (strike.flags & 4096) != 0 {
      return s"vehicle \(strike.source) of player \(strike.player)";
    }
    return (strike.flags & 1024) != 0 ? s"npc \(strike.attacker) of player \(strike.player)" : s"player \(strike.player)";
  }

  // "Items.X (Cyb_MantisBlades)", or "no weapon".
  public static func WeaponText(weapon: wref<WeaponObject>) -> String {
    if !IsDefined(weapon) {
      return "no weapon";
    }
    let record = weapon.GetWeaponRecord();
    let kind = IsDefined(record) && IsDefined(record.ItemType()) ? ToString(record.ItemType().Type()) : "?";
    return s"\(TandemNames.Of(ItemID.GetTDBID(weapon.GetItemID()))) (\(kind))";
  }

  // The guest's hit as one of its puppet's on our NPC: its attack, weapon
  // (the puppet holds the guest's, in the hand that made it), type, flags,
  // the hit shape it landed on, and its damage (for how strongly the NPC
  // reacts).
  private func StrikeHit(body: ref<ScriptedPuppet>, strike: ref<TandemStrike>) -> ref<gameHitEvent> {
    let instigator = strike.instigator;
    // (A stand-in for a record we lack only names the hit: Process applies
    // the guest's numbers, StrikeLoss.)
    let record = TandemCombat.AttackRecord(this.m_game, strike.attack, (strike.flags & 4) != 0);
    let weapon = TandemOutcomes.StrikeWeapon(instigator, strike.flags);
    if (strike.flags & 512) != 0 {
      let held = TandemPresenceSync.WeaponOf(instigator, true);
      if IsDefined(held) {
        TandemNative.LogDebug(s"outcomes: \(strike.npc) struck by player \(strike.player) with its puppet's left weapon (\(TandemNames.Of(ItemID.GetTDBID(held.GetItemID()))))");
      } else {
        TandemNative.LogDebug(s"outcomes: \(strike.npc) struck by player \(strike.player) with its left hand's weapon, which its puppet does not hold: the hit is its active weapon's");
      }
    }
    // A vehicle's or a device's: our copy of it is the hit's source (else
    // the instigator itself: TakeStrike, TakeNpcStrike).
    let source = strike.sourceBody;
    let context: AttackInitContext;
    context.record = record;
    context.instigator = instigator;
    context.source = source;
    context.weapon = weapon;
    let hit = new gameHitEvent();
    hit.attackData = new AttackData();
    hit.target = body;
    hit.hitPosition = strike.position;
    hit.hitDirection = strike.direction;
    hit.attackData.SetAttackDefinition(IAttack.Create(context));
    hit.attackData.SetInstigator(instigator);
    hit.attackData.SetSource(source);
    hit.attackData.SetWeapon(weapon);
    hit.attackData.SetAttackType(IntEnum<gamedataAttackType>(strike.attackType));
    hit.attackData.SetAttackPosition(instigator.GetWorldPosition());
    // The guest found it hostile: our attitude check must not drop it.
    hit.attackData.AddFlag(hitFlag.FriendlyFire, n"tandem_strike");
    hit.attackData.AddFlag(hitFlag.DontShowDamageFloater, n"tandem_strike");
    if (strike.flags & 1) != 0 {
      hit.attackData.AddFlag(hitFlag.WeakspotHit, n"tandem_strike");
    }
    if (strike.flags & 2) != 0 {
      hit.attackData.AddFlag(hitFlag.CriticalHit, n"tandem_strike");
    }
    if (strike.flags & 16) != 0 {
      hit.attackData.AddFlag(hitFlag.Nonlethal, n"tandem_strike");
    }
    if (strike.flags & 128) != 0 {
      hit.attackData.AddFlag(hitFlag.Headshot, n"tandem_strike");
    }
    if (strike.flags & 256) != 0 {
      hit.attackData.AddFlag(hitFlag.ForceDismember, n"tandem_strike");
    }
    hit.attackComputed = new gameAttackComputed();
    hit.attackComputed.SetAttackValue(strike.damage, gamedataDamageType.Physical);
    // The hit shape: the NPC's hit reaction needs one (GetBodyPart), and
    // reads the zone, the dismemberable part and the kind of shape from it.
    if strike.zone >= 0 && strike.zone < 255 {
      let data = new HitShapeUserDataBase();
      data.m_hitReactionZone = IntEnum<EHitReactionZone>(strike.zone);
      data.m_dismembermentPart = IntEnum<EAIDismembermentBodyPart>(strike.part);
      data.m_hitShapeType = IntEnum<EHitShapeType>(strike.shape);
      data.m_hitShapeTag = strike.zone == 0 ? n"Head" : n"Body";
      let landed: HitShapeResult;
      landed.hitPositionEnter = strike.position;
      landed.hitPositionExit = strike.position;
      let shape: HitShapeData;
      shape.userData = data;
      shape.result = landed;
      let shapes: HitRepresentationQueryResult;
      ArrayPush(shapes.hitShapes, shape);
      hit.hitRepresentationResult = shapes;
    }
    return hit;
  }

  // Host: where DamageSystem.Process would run for a strike's hit. What the
  // guest's game computed goes onto the pools; the damage events the game
  // sends after its own damage follow (damage history: the killer, the
  // non-lethal knock-out; hit reaction strength).
  public func ApplyStrike(hitEvent: ref<gameHitEvent>) -> Void {
    let strike = hitEvent.tandemStrike;
    if !IsDefined(strike) {
      return;
    }
    let body = hitEvent.target as ScriptedPuppet;
    if !IsDefined(body) || hitEvent.attackData.HasFlag(hitFlag.DealNoDamage) {
      let godMode = GameInstance.GetGodModeSystem(this.m_game);
      let alive = IsDefined(body) && !body.IsDead();
      let invulnerable = IsDefined(body) && godMode.HasGodMode(body.GetEntityID(), gameGodModeType.Invulnerable);
      TandemNative.LogDebug(s"outcomes: player \(strike.player)'s strike on \(strike.npc) deals no damage here (alive \(alive), invulnerable \(invulnerable), friendly fire ignored \(hitEvent.attackData.HasFlag(hitFlag.FriendlyFireIgnored)))");
      return;
    }
    let loss = this.ApplyPools(body, strike, hitEvent.attackData.GetInstigator());
    // The weapon its puppet struck with, here: an arm's cyberware (mantis
    // blades, gorilla arms, monowire) is held as one (combat-coverage.md).
    TandemNative.LogDebug(s"outcomes: npc \(strike.npc) took \(TandemOutcomes.StrikerText(strike))'s strike (\(TandemNames.Of(strike.attack))): \(FloatToStringPrec(loss, 1)) health, with \(TandemOutcomes.WeaponText(hitEvent.attackData.GetWeapon()))");
    hitEvent.attackData.AddFlag(hitFlag.SuccessfulAttack, n"tandem_strike");
    if loss > 0.0 {
      let received = new gameDamageReceivedEvent();
      received.totalDamageReceived = loss;
      received.hitEvent = hitEvent;
      body.QueueEvent(received);
    }
  }

  // A strike with no hit here (no body of its striker): the pools only. One
  // that kills plays the death a killing hit plays, on our body and told to
  // every copy (TandemReactionsSync.DiesUnhit).
  private func PoolsOnly(body: ref<ScriptedPuppet>, strike: ref<TandemStrike>) -> Void {
    this.ApplyPools(body, strike, null);
    if strike.killed {
      TandemReactionsSync.DiesUnhit(body, strike.direction);
    }
  }

  // job thread safe: its one write is the strike's own `killed`, one strike per hit (hitEvent.tandemStrike on a job thread) or per event (the tick)
  private func ApplyPools(body: ref<ScriptedPuppet>, strike: ref<TandemStrike>, instigator: wref<GameObject>) -> Float {
    let id = Cast<StatsObjectID>(body.GetEntityID());
    let pools = GameInstance.GetStatPoolsSystem(this.m_game);
    let health = pools.GetStatPoolValue(id, gamedataStatPoolType.Health, false);
    let maxHealth = GameInstance.GetStatsSystem(this.m_game).GetStatValue(id, gamedataStatType.Health);
    let immortal = GameInstance.GetGodModeSystem(this.m_game).HasGodMode(body.GetEntityID(), gameGodModeType.Immortal);
    let loss = TandemFight.StrikeLoss(health, maxHealth, strike.damage, strike.flags, strike.minHealth, immortal);
    if (strike.flags & 8) != 0 && !immortal {
      // An instant kill (finisher, Kill flag), as the game does it.
      pools.RequestSettingStatPoolMinValue(id, gamedataStatPoolType.Health, instigator);
    } else if loss > 0.0 {
      pools.RequestChangingStatPoolValue(id, gamedataStatPoolType.Health, -loss, instigator, false, false);
    }
    if strike.poise > 0.0 && body.CanReceivePoiseDamage() {
      pools.RequestChangingStatPoolValue(id, gamedataStatPoolType.Poise, -strike.poise, instigator, false, false);
    }
    TandemNative.LogDebug(s"outcomes: \(strike.npc) struck by \(TandemOutcomes.StrikerText(strike)): \(loss) of \(health) health, \(strike.poise) poise, flags \(strike.flags), zone \(strike.zone)");
    // A lethal strike kills, as the guest's game measured it: the health
    // pool alone stops at the defeat mechanic's 0.1 % (NPCDeathListener),
    // and the hit reaction that kills a defeated NPC in vanilla's own hit
    // did not for a strike (2026-11-19: one more hit was needed). A
    // non-lethal one leaves it to the defeat mechanic: knocked out.
    // Under the conditions of vanilla's own killing hit (combat::StrikeKills,
    // HitReactionComponent.CanDieCondition): a boss or a MaxTac unit is
    // defeated first, a fist fight's opponent never killed; the pool's own
    // limit lays those down alive and their quest takes it from there (a
    // guest's last bullet killed a cyberpsycho or a story boss outright,
    // where the host's own would have left it defeated: by reading,
    // 2026-12-13).
    let lethal = TandemFight.StrikeKills(strike.flags, loss, health, immortal, TandemOutcomes.DefeatFirst(body, instigator));
    if lethal {
      if !body.IsDead() {
        strike.killed = true;
        body.Kill(instigator, false, false);
      }
      this.Dismember(body, strike, instigator);
    }
    return loss;
  }

  // The limb a killing strike cuts off, by the rules of the game's hit
  // reaction (HitReactionComponent.ProcessWoundsAndDismemberment,
  // GetDismembermentWoundType, DismembermentConditions): a forced
  // dismemberment, an explosion, or a blade's melee kill cuts the part the
  // strike landed on (not the torso, but by an explosion); a blade's wound
  // is clean, other melee a hole, the rest coarse. Through the wrapped
  // RequestDismemberment, so every proxy loses it too (NpcWound).
  private func Dismember(body: ref<ScriptedPuppet>, strike: ref<TandemStrike>, instigator: wref<GameObject>) -> Void {
    // The hit shape's part (a script enum, -1..5) as the dismemberment's
    // (native, other values), by name as HitShapeUserDataBase does.
    let shape = new HitShapeUserDataBase();
    shape.m_dismembermentPart = IntEnum<EAIDismembermentBodyPart>(strike.part);
    if strike.part < 0 || strike.part > 5 {
      return;
    }
    let part = HitShapeUserDataBase.GetDismembermentBodyPart(shape);
    let attackType = IntEnum<gamedataAttackType>(strike.attackType);
    let melee = (strike.flags & 4) != 0;
    let explosion = AttackData.IsDismembermentCause(attackType);
    let clean = false;
    let weapon = TandemOutcomes.StrikeWeapon(instigator, strike.flags);
    if IsDefined(weapon) && IsDefined(weapon.GetWeaponRecord()) {
      let kind = weapon.GetWeaponRecord().ItemType().Type();
      clean = Equals(kind, gamedataItemType.Cyb_NanoWires) || Equals(kind, gamedataItemType.Cyb_MantisBlades) || Equals(kind, gamedataItemType.Wea_Katana) || Equals(kind, gamedataItemType.Wea_ShortBlade) || Equals(kind, gamedataItemType.Wea_LongBlade) || Equals(kind, gamedataItemType.Wea_Axe) || Equals(kind, gamedataItemType.Wea_Chainsword) || Equals(kind, gamedataItemType.Wea_Machete) || Equals(kind, gamedataItemType.Wea_Sword);
    }
    let forced = (strike.flags & 256) != 0;
    if !forced && !explosion && !(melee && clean) {
      return;
    }
    if Equals(part, gameDismBodyPart.BODY) && !explosion {
      return; // the torso: only an explosion takes it apart
    }
    let wound = clean ? gameDismWoundType.CLEAN : melee ? gameDismWoundType.HOLE : gameDismWoundType.COARSE;
    DismembermentComponent.RequestDismemberment(body, part, wound, strike.position);
    TandemNative.Log(s"outcomes: \(strike.npc)'s killing strike cuts part \(TandemOutcomes.PartIndex(part)) (wound \(TandemOutcomes.WoundIndex(wound)), weapon \(IsDefined(weapon) ? TandemNames.Of(ItemID.GetTDBID(weapon.GetItemID())) : "none"))");
  }

  // ---- wounds: the host decides, every proxy shows ----

  // DismembermentComponent.RequestDismemberment (wrapped below): false to
  // leave it out.
  public func OnDismember(obj: ref<GameObject>, part: gameDismBodyPart, wound: gameDismWoundType, at: Vector4) -> Bool {
    let system = TandemCombat.System(this.m_game);
    if !IsDefined(system) || system.You() == 0u {
      return true;
    }
    let own = system.Npcs();
    if IsDefined(own) && own.OwnsEntity(obj.GetEntityID()) {
      let npc = system.SharedNpcOf(obj.GetEntityID());
      if npc != 0u {
        let by = 0u;
        let npcBody = obj as NPCPuppet;
        if IsDefined(npcBody) {
          let hitter = npcBody.GetLastHitInstigator();
          if IsDefined(hitter) {
            by = hitter.IsPlayer() ? system.You() : system.PlayerOfPuppet(hitter.GetEntityID());
          }
        }
        this.SendCut(npc, by, part, wound, at);
      }
      return true;
    }
    // A proxy's limbs are its owner's to cut.
    return this.m_replaying || !IsDefined(own) || !own.IsProxyEntity(obj.GetEntityID());
  }

  // Host (an NPC's owner): its cut to the games that show it, one
  // NpcWound per limb. gameDismBodyPart is a mask of the ragdoll's bodies
  // (physicsRagdollBodyPartE: HEAD 1, LEFT_ARM 14 its upper arm, forearm
  // and hand, ... BODY 8192; RED4ext.SDK DismBodyPart.hpp): vanilla asks
  // for one whole limb at a time; any other mask goes as the whole limbs
  // in it, and what is left of it (part of a limb) as a fallback.
  private func SendCut(npc: Uint32, by: Uint32, part: gameDismBodyPart, wound: gameDismWoundType, at: Vector4) -> Void {
    let index = TandemOutcomes.PartIndex(part);
    if index >= 0 {
      TandemFight.SendWound(npc, by, index, TandemOutcomes.WoundIndex(wound), at);
      TandemNative.Log(s"outcomes: \(npc) loses part \(index) (wound \(TandemOutcomes.WoundIndex(wound)), player \(by)'s hit)");
      return;
    }
    let left = EnumInt(part);
    let limb = 0;
    while limb < 6 {
      let mask = EnumInt(TandemOutcomes.PartOf(limb));
      if (left & mask) == mask {
        left -= mask;
        TandemFight.SendWound(npc, by, limb, TandemOutcomes.WoundIndex(wound), at);
        TandemNative.Log(s"outcomes: \(npc) loses part \(limb) of parts \(EnumInt(part)) (wound \(TandemOutcomes.WoundIndex(wound)), player \(by)'s hit)");
      }
      limb += 1;
    }
    if left != 0 {
      TandemDegraded.Fallback("limb cut unshared", s"npc \(npc): its cut of ragdoll bodies \(left) (of parts \(EnumInt(part))) is no whole limb: its copies keep them");
    }
  }

  // An owner's cut on our proxy of its NPC: kept on the proxy, put on its
  // body by ShowWounds (now, with its death, or on a body made later).
  private func Wound(event: TandemFightEvent, you: Uint32, npcs: ref<TandemNpcs>, now: Float) -> Void {
    let proxy = npcs.ProxyOf(event.npc);
    if !IsDefined(proxy) {
      TandemNative.LogDebug(s"outcomes: npc \(event.npc) loses part \(event.part): no proxy of it here");
      return;
    }
    // The same limb said again (its owner's strike and its hit reaction
    // both cut it): one request here.
    for packed in proxy.wounds {
      if packed % 8 == event.part {
        TandemNative.LogDebug(s"outcomes: proxy \(event.npc) loses part \(event.part) again: one cut");
        return;
      }
    }
    ArrayPush(proxy.wounds, event.part + 8 * event.shape + (event.player == you ? 64 : 0));
    proxy.woundAt = now;
    proxy.woundPosition = Vector4(event.x, event.y, event.z, 1.0);
    let body = npcs.ProxyBody(proxy.id) as ScriptedPuppet;
    TandemNative.Log(s"outcomes: proxy \(event.npc) loses part \(event.part) (wound \(event.shape), player \(event.player)'s hit; its body \(TandemOutcomes.BodyStateText(body, proxy)))");
    if !ArrayContains(this.m_woundsWaiting, event.npc) {
      ArrayPush(this.m_woundsWaiting, event.npc);
    }
    this.ShowWaitingWounds(now, npcs);
  }

  private func ShowWaitingWounds(now: Float, npcs: ref<TandemNpcs>) -> Void {
    let waiting: array<Uint32>;
    for npc in this.m_woundsWaiting {
      let proxy = npcs.ProxyOf(npc);
      if IsDefined(proxy) && !this.ShowWounds(proxy, npcs, now) {
        ArrayPush(waiting, npc);
      }
    }
    this.m_woundsWaiting = waiting;
  }

  // Its owner's cuts the proxy's present body has not had (false: some are
  // still to come), put on once its ragdoll exists (npcs::WoundDue: its
  // owner's cut takes its ragdoll's bodies, ours on a body not yet
  // ragdolling took none, pair-arms 2026-12-21): a live body waits for its
  // death first (Npcs.Die), a dead or down one for its ragdoll (a corpse
  // told forces one, Corpses.reds), each a few seconds at most; a body made
  // later (Ready, Rebody) gets them all. Our own hit's cut is the game's
  // request once (its sound, our on-dismember perk); the rest, and again on
  // a new body, the component's event.
  // In a session only (ShowWounds).
  public static func ShowWoundsOf(game: GameInstance, proxy: ref<TandemNpcProxy>, npcs: ref<TandemNpcs>, now: Float) -> Void {
    let outcomes = TandemOutcomes.Of(game);
    if IsDefined(outcomes) {
      outcomes.ShowWounds(proxy, npcs, now);
    }
  }

  public func ShowWounds(proxy: ref<TandemNpcProxy>, npcs: ref<TandemNpcs>, now: Float) -> Bool {
    if proxy.woundsShown >= ArraySize(proxy.wounds) {
      return true;
    }
    let body = npcs.ProxyBody(proxy.id) as ScriptedPuppet;
    if !IsDefined(body) {
      return false;
    }
    let npc = body as NPCPuppet;
    let ragdolling = IsDefined(npc) && npc.IsRagdolling();
    let down = proxy.dead || proxy.down || body.IsDead();
    let waited = now - proxy.woundAt;
    if !TandemNpcRules.WoundDue(down, ragdolling, waited) {
      return false;
    }
    let first = proxy.woundsShown;
    this.Cut(proxy, body, proxy.woundsShown);
    proxy.woundsShown = ArraySize(proxy.wounds);
    proxy.recut = false;
    TandemNative.Log(s"outcomes: proxy \(proxy.npc)'s body cut as its owner's: \(proxy.woundsShown - first) part(s) after \(FloatToStringPrec(waited, 2)) s, \(ragdolling ? "on its ragdoll" : "no ragdoll yet") (\(TandemOutcomes.BodyStateText(body, proxy)))");
    return true;
  }

  // A copy laid with more ragdoll bodies than its owner told, after its
  // cuts (Corpses.reds, npcs::RecutDue): its cuts put on again, once, on its
  // ragdoll.
  public func Recut(proxy: ref<TandemNpcProxy>, body: ref<ScriptedPuppet>, told: Int32, ours: Int32) -> Void {
    proxy.recut = true;
    this.Cut(proxy, body, 0);
    TandemNative.Log(s"outcomes: proxy \(proxy.npc)'s ragdoll has \(ours) bodies, its owner's \(told): its \(ArraySize(proxy.wounds)) cut(s) put on again (\(TandemOutcomes.BodyStateText(body, proxy)))");
  }

  // Its cuts from `from` on, on its body.
  private func Cut(proxy: ref<TandemNpcProxy>, body: ref<ScriptedPuppet>, from: Int32) -> Void {
    let wounds = proxy.wounds;
    let i = from;
    while i < ArraySize(wounds) {
      let packed = wounds[i];
      let part = TandemOutcomes.PartOf(packed % 8);
      let wound = TandemOutcomes.WoundOf((packed / 8) % 8);
      if packed >= 64 {
        proxy.wounds[i] = packed - 64;
        this.m_replaying = true;
        DismembermentComponent.RequestDismemberment(body, part, wound, proxy.woundPosition);
        this.m_replaying = false;
      } else {
        let cut = new DismembermentEvent();
        cut.m_bodyPart = part;
        cut.m_woundType = wound;
        cut.m_strength = 8.0;
        body.QueueEvent(cut);
      }
      i += 1;
    }
  }

  // "dead, ragdolling false, 0 flesh and 0 cyber bodies cut", for the log:
  // what a cut lands on (its owner's lands before its ragdoll), and the
  // ragdoll bodies the body lost so far (GetDismemberedLimbCount: physics
  // bodies, the bits of the dismembered mask).
  public static func BodyStateText(body: ref<ScriptedPuppet>, proxy: ref<TandemNpcProxy>) -> String {
    if !IsDefined(body) {
      return "not here yet";
    }
    let npc = body as NPCPuppet;
    let state = body.IsDead() ? "dead" : proxy.down ? "down" : "alive";
    return s"\(state), ragdolling \(IsDefined(npc) && npc.IsRagdolling()), \(TandemOutcomes.CutText(body))";
  }

  // "2 flesh and 0 cyber bodies cut" (its ragdoll's bodies dismembered).
  public static func CutText(body: ref<ScriptedPuppet>) -> String {
    let component = body.GetDismembermentComponent();
    if !IsDefined(component) {
      return "no dismemberment component";
    }
    let cut = component.GetDismemberedLimbCount();
    return s"\(cut.fleshDismemberments) flesh and \(cut.cyberDismemberments) cyber bodies cut";
  }

  // ---- the Relic tree (docs/research/coop-perks.md §4) ----

  // Status effects the Relic's arm attacks put on their target without
  // naming an instigator: the Mantis Blades' leap dismemberment
  // (DamageSystem, final.reds 85964), the Gorilla Arms' and the Mantis
  // Blades' grand finale marks (NPCPuppet.OnApplyRelicMeleewareDamageOnNPCEvent,
  // 128094, 128101). On a guest they land on a proxy and reach the host's
  // NPC like any effect of our hit (Combat.reds). The marks act on a dead
  // or defeated NPC (NPCPuppet.OnStatusEffectApplied, 126466-126475: the
  // one-punch ragdoll, the grand finale's dismemberment), so the host puts
  // them on its NPC dead or not (Npcs.reds ApplyEffect).
  public static func IsRelicMark(effect: TweakDBID) -> Bool {
    return effect == t"BaseStatusEffect.MantisBladesRelicDismemberment" || effect == t"BaseStatusEffect.GorillaArmsOnePunchNPCMark" || effect == t"BaseStatusEffect.MantisBladesGrandFinaleNPCMark";
  }

  // The session NPC a proxy stands for, dead (its owner said so, after
  // our hit) or alive; 0 for one we run (any game
  // shows proxies now, regions.md: the host too).
  public static func ProxyEvenDead(game: GameInstance, proxy: ref<GameObject>) -> Uint32 {
    let system = TandemCombat.System(game);
    let npcs = IsDefined(system) && system.You() != 0u ? system.Npcs() : null;
    return IsDefined(npcs) && npcs.IsProxyEntity(proxy.GetEntityID()) ? npcs.NpcOf(proxy.GetEntityID()) : 0u;
  }

  // The NPC's owner (the host, or a guest for an NPC of its own,
  // regions.md): another V's one-punch mark landing on a dead or defeated
  // NPC we run, which sends the one-punch slow motion to "the player"
  // (126466-126472): our V, for a punch that is not ours. The puncher's own
  // game gave it to its V already (a local slow motion, Time.reds).
  public static func IsGuestsOnePunch(npc: ref<NPCPuppet>, evt: ref<ApplyStatusEffectEvent>) -> Bool {
    if !IsDefined(evt.staticData) || !evt.staticData.GameplayTagsContains(n"OnePunchedMark") || !TandemOwn.Entity(npc.GetGame(), npc.GetEntityID()) {
      return false;
    }
    if !npc.IsDead() && !ScriptedPuppet.IsDefeated(npc) && !npc.IsAboutToDieOrDefeated() {
      return false;
    }
    let system = TandemCombat.System(npc.GetGame());
    return IsDefined(system) && system.PlayerOfPuppet(evt.instigatorEntityID) != 0u;
  }

  public func DropOnePunchSlowMo() -> Void {
    let now = EngineTime.ToFloat(GameInstance.GetSimTime(this.m_game));
    if now > this.m_slowMoDropUntil {
      this.m_slowMoDrops = 0;
    }
    this.m_slowMoDrops += 1;
    this.m_slowMoDropUntil = now + TDB.GetFloat(t"Items.StrongArms.slowMoDelay") + 1.0;
  }

  public func DropsOnePunchSlowMo() -> Bool {
    let now = EngineTime.ToFloat(GameInstance.GetSimTime(this.m_game));
    if this.m_slowMoDrops <= 0 || now > this.m_slowMoDropUntil {
      this.m_slowMoDrops = 0;
      return false;
    }
    this.m_slowMoDrops -= 1;
    return true;
  }

  // The NPC's owner: an instant dismemberment (StatusEffectManagerComponent,
  // 321244: any effect tagged Dismember, as the grand finale's) on an NPC we
  // run whose V is another player: the effect named them, or their hit was
  // the NPC's last.
  public static func IsGuestsDismemberment(owner: ref<GameObject>, instigator: EntityID) -> Bool {
    let system = IsDefined(owner) && TandemOwn.Entity(owner.GetGame(), owner.GetEntityID()) ? TandemCombat.System(owner.GetGame()) : null;
    if !IsDefined(system) || system.You() == 0u {
      return false;
    }
    if EntityID.IsDefined(instigator) {
      return system.PlayerOfPuppet(instigator) != 0u;
    }
    let npc = owner as NPCPuppet;
    let hitter: wref<GameObject> = null;
    if IsDefined(npc) {
      hitter = npc.GetLastHitInstigator();
    }
    return IsDefined(hitter) && system.PlayerOfPuppet(hitter.GetEntityID()) != 0u;
  }

  // ---- limbs on the wire ----
  // gameDismBodyPart and gameDismWoundType are native enums whose values
  // are not the scripts' 0..5 (LEFT_ARM is 14, 2026-11-19): NpcWound carries
  // the script order, mapped by name both ways.

  public static func PartIndex(part: gameDismBodyPart) -> Int32 {
    if Equals(part, gameDismBodyPart.LEFT_ARM) {
      return 0;
    }
    if Equals(part, gameDismBodyPart.RIGHT_ARM) {
      return 1;
    }
    if Equals(part, gameDismBodyPart.LEFT_LEG) {
      return 2;
    }
    if Equals(part, gameDismBodyPart.RIGHT_LEG) {
      return 3;
    }
    if Equals(part, gameDismBodyPart.HEAD) {
      return 4;
    }
    if Equals(part, gameDismBodyPart.BODY) {
      return 5;
    }
    return -1;
  }

  public static func PartOf(index: Int32) -> gameDismBodyPart {
    switch index {
      case 0:
        return gameDismBodyPart.LEFT_ARM;
      case 1:
        return gameDismBodyPart.RIGHT_ARM;
      case 2:
        return gameDismBodyPart.LEFT_LEG;
      case 3:
        return gameDismBodyPart.RIGHT_LEG;
      case 4:
        return gameDismBodyPart.HEAD;
      default:
        return gameDismBodyPart.BODY;
    }
  }

  public static func WoundIndex(wound: gameDismWoundType) -> Int32 {
    if Equals(wound, gameDismWoundType.CLEAN) {
      return 0;
    }
    if Equals(wound, gameDismWoundType.COARSE) {
      return 1;
    }
    return 2;
  }

  public static func WoundOf(index: Int32) -> gameDismWoundType {
    switch index {
      case 0:
        return gameDismWoundType.CLEAN;
      case 1:
        return gameDismWoundType.COARSE;
      default:
        return gameDismWoundType.HOLE;
    }
  }

  // ---- a V keeps its limbs (the wraps at the end) ----

  // Whether `obj` is a V (ours, or a remote player's puppet): it is never
  // cut or crippled. Logged as `why` for a puppet.
  public static func KeepsLimbs(obj: wref<GameObject>, why: String) -> Bool {
    if !IsDefined(obj) {
      return false;
    }
    if obj.IsPlayer() {
      // Solo is vanilla: our V's limbs are ours to keep only in a session.
      return TandemNative.IsStarted();
    }
    let player = TandemCombat.PuppetPlayer(obj.GetGame(), obj);
    if player == 0u {
      return false;
    }
    TandemNative.Log(s"outcomes: player \(player)'s puppet keeps its limbs (\(why))");
    return true;
  }

  // A crippled or dismembered status effect (HitReactionComponent's
  // BaseStatusEffect.Crippled*, Dismembered*): never on a V.
  public static func IsLimbEffect(record: wref<StatusEffect_Record>) -> Bool {
    if !IsDefined(record) {
      return false;
    }
    if IsDefined(record.StatusEffectType()) && Equals(record.StatusEffectType().Type(), gamedataStatusEffectType.Crippled) {
      return true;
    }
    // The game's Crippled* and Dismembered* records, by id (records::KindsOf).
    return (TandemRestrictions.Kinds(record) & 32) != 0;
  }

  // (test, tools/game.sh cmd puppet limbs) every way a limb could go, on
  // a remote player's puppet: each one must be refused.
  public static func TestLimbs(game: GameInstance, puppet: ref<GameObject>) -> Void {
    if !IsDefined(puppet) {
      TandemNative.Log("puppet limbs: no puppet");
      return;
    }
    let at = puppet.GetWorldPosition();
    DismembermentComponent.RequestDismemberment(puppet, gameDismBodyPart.LEFT_ARM, gameDismWoundType.CLEAN, at);
    let cut = new DismembermentEvent();
    cut.m_bodyPart = gameDismBodyPart.RIGHT_LEG;
    cut.m_woundType = gameDismWoundType.COARSE;
    cut.m_strength = 8.0;
    puppet.QueueEvent(cut);
    let blast = new DismembermentExplosionEvent();
    blast.m_epicentrum = at;
    blast.m_strength = 50.0;
    puppet.QueueEvent(blast);
    StatusEffectHelper.ApplyStatusEffect(puppet, t"BaseStatusEffect.CrippledLegLeft");
    TandemNative.Log("puppet limbs: dismemberment request, event, explosion and a crippled leg sent to the puppet");
  }

  // ---- a V's hits on another V: the attacker's game, once ----

  // Our V's hit (a shot, a blade, an explosion, a pressure wave: a grenade,
  // a barrel we set off) reaching another V's puppet: that V's game applies
  // it, while the session's rules allow friendly fire (TandemFight
  // .FriendlyFire, the host's tandem.ini). Off, it is dropped here as
  // vanilla drops a hit on a friend (CheckForQuickExit).
  public static func IsOurHit(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Bool {
    let instigator = hitEvent.attackData.GetInstigator();
    let player = GetPlayer(game);
    return IsDefined(instigator) && IsDefined(player) && instigator.GetEntityID() == player.GetEntityID() && !AttackData.IsDoT(hitEvent.attackData);
  }

  // The area ones (kept for the target-side stages, Combat.reds OnPuppet).
  public static func IsOurArea(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Bool {
    return TandemOutcomes.IsOurHit(game, hitEvent) && AttackData.IsAreaOfEffect(hitEvent.attackData.GetAttackType());
  }

  // Our hit on another V's puppet goes to their game: friendly fire on. Not
  // our car running into it: that V's game runs the collision of its copy
  // of our car with its V (PlayerPuppet.OnCarHitPlayer), once, either rule.
  // Nor into the car it rides in, nor a crash of ours with it aboard. Nor what
  // the game aims by itself (TandemPartnerFire.AimedByGame).
  public static func HurtsPartner(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Bool {
    return TandemOutcomes.IsOurHit(game, hitEvent) && TandemFight.FriendlyFire() && !TandemCombat.IsVehicleCollision(hitEvent) && !TandemCombat.IsPassengersCrash(hitEvent) && !TandemPartnerFire.AimedByGame(game, hitEvent);
  }

  public static func SendAreaHit(game: GameInstance, victim: Uint32, hitEvent: ref<gameHitEvent>) -> Void {
    let values = hitEvent.attackComputed;
    let weapon = hitEvent.attackData.GetWeapon();
    let weaponId = TDBID.None();
    if IsDefined(weapon) {
      weaponId = ItemID.GetTDBID(weapon.GetItemID());
    }
    let attackId = TDBID.None();
    let definition = hitEvent.attackData.GetAttackDefinition();
    if IsDefined(definition) && IsDefined(definition.GetRecord()) {
      attackId = definition.GetRecord().GetID();
    }
    let physical = values.GetAttackValue(gamedataDamageType.Physical);
    let thermal = values.GetAttackValue(gamedataDamageType.Thermal);
    let electric = values.GetAttackValue(gamedataDamageType.Electric);
    let chemical = values.GetAttackValue(gamedataDamageType.Chemical);
    TandemFight.SendAreaHit(victim, physical, thermal, electric, chemical, EnumInt(hitEvent.attackData.GetAttackType()), TandemCombat.Flags(hitEvent), hitEvent.hitPosition, hitEvent.hitDirection, attackId, weaponId, TandemPartnerFire.ShotTime(game, hitEvent));
    TandemNative.Log(s"outcomes: our hit (type \(EnumInt(hitEvent.attackData.GetAttackType()))) on player \(victim)'s puppet: \(physical) physical, \(thermal) thermal, sent to their game (friendly fire on): \(TandemNames.Of(attackId))");
  }

  // Another V's hit on our V (friendly fire on): run here as a hit from
  // their puppet, by our rules (our armour, perks, block, dodge, difficulty:
  // the target's side).
  private func TakeAreaHit(event: TandemFightEvent, npcs: ref<TandemNpcs>) -> Void {
    let player = GetPlayer(this.m_game);
    let attacker = TandemNpcs.PuppetOf(this.m_game, event.player);
    if !IsDefined(player) {
      return;
    }
    if !TandemFight.FriendlyFire() {
      TandemNative.Log(s"outcomes: player \(event.player)'s hit on our V dropped: friendly fire is off");
      return;
    }
    let record = TandemCombat.AttackRecord(this.m_game, event.attack, false);
    let source: ref<GameObject> = player;
    if IsDefined(attacker) {
      source = attacker;
    }
    let context: AttackInitContext;
    context.record = record;
    context.instigator = attacker;
    context.source = source;
    let hit = new gameHitEvent();
    hit.attackData = new AttackData();
    hit.target = player;
    hit.hitPosition = Vector4(event.x, event.y, event.z, 1.0);
    hit.hitDirection = Vector4(event.dx, event.dy, event.dz, 0.0);
    hit.attackData.SetAttackDefinition(IAttack.Create(context));
    hit.attackData.SetInstigator(attacker);
    hit.attackData.SetSource(source);
    hit.attackData.SetAttackType(IntEnum<gamedataAttackType>(event.attackType));
    hit.attackData.SetAttackPosition(hit.hitPosition);
    // From a friend: our friendly-fire check must not drop it.
    hit.attackData.AddFlag(hitFlag.FriendlyFire, n"tandem_area_hit");
    hit.attackData.AddFlag(hitFlag.CanDamageSelf, n"tandem_area_hit");
    if (event.flags & 2) != 0 {
      hit.attackData.AddFlag(hitFlag.CriticalHit, n"tandem_area_hit");
    }
    hit.attackComputed = new gameAttackComputed();
    hit.attackComputed.SetAttackValue(event.physical, gamedataDamageType.Physical);
    hit.attackComputed.SetAttackValue(event.thermal, gamedataDamageType.Thermal);
    hit.attackComputed.SetAttackValue(event.electric, gamedataDamageType.Electric);
    hit.attackComputed.SetAttackValue(event.chemical, gamedataDamageType.Chemical);
    npcs.Forward(hit, 0.0);
    hit.tandemForwarded.shot = TandemFight.PartnerShot(event.player, event.flags);
    GameInstance.GetDamageSystem(this.m_game).QueueHitEvent(hit, player);
    TandemNative.Log(s"outcomes: player \(event.player)'s area effect on our V: \(event.physical) physical, \(event.thermal) thermal, type \(event.attackType)");
  }

  // ---- a guest's defence against our NPC (host) ----

  // A guest blocked (level 1) or parried (2) our NPC's attack on its V, by
  // its game's rules: our NPC gets what vanilla's attacker gets then
  // (DamageManager.ProcessDefensiveState: the animation event, the AI event
  // and, for a block, the signal), so it recoils, staggers or changes its
  // next move as it would against our own V.
  private func TakeDefended(event: TandemFightEvent, npcs: ref<TandemNpcs>) -> Void {
    let body = GameInstance.FindEntityByID(this.m_game, npcs.EntityOfNpc(event.npc)) as ScriptedPuppet;
    if !IsDefined(body) || body.IsDead() {
      return;
    }
    let ai = new AIEvent();
    if event.level == 2 {
      AnimationControllerComponent.PushEvent(body, n"myAttackParried");
      ai.name = n"MyAttackParried";
    } else {
      AnimationControllerComponent.PushEvent(body, n"myAttackBlocked");
      ScriptedPuppet.SendActionSignal(body, n"BlockSignal", 0.3);
      ai.name = n"MyAttackBlocked";
    }
    body.QueueEvent(ai);
    TandemNative.Log(s"outcomes: player \(event.player) \(event.level == 2 ? "parried" : "blocked") \(event.npc)'s attack: it gets the recoil");
  }

  // Any game: a proxy's attack on our V (its owner's hit, PlayerHit) ended
  // blocked or parried here (ProcessPipeline, Combat.reds): the NPC's owner
  // hears of it (the host, or a guest for an NPC of its own, regions.md).
  public static func ReportDefence(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Void {
    if !IsDefined(hitEvent.attackData) {
      return;
    }
    let player = GetPlayer(game);
    let instigator = hitEvent.attackData.GetInstigator();
    if !IsDefined(player) || !IsDefined(instigator) || hitEvent.target != player {
      return;
    }
    let npc = TandemCombat.ProxyNpc(game, instigator);
    if npc == 0u {
      return;
    }
    let data = hitEvent.attackData;
    let how = 0;
    if data.HasFlag(hitFlag.WasDeflected) || data.HasFlag(hitFlag.WasBulletParried) || data.HasFlag(hitFlag.WasBulletDeflected) {
      how = 2;
    } else if data.WasBlocked() || data.HasFlag(hitFlag.WasBulletBlocked) {
      how = 1;
    }
    if how != 0 {
      TandemFight.SendDefended(npc, how);
      TandemNative.Log(s"outcomes: npc \(npc)'s attack \(how == 2 ? "parried" : "blocked") by our V, its owner told");
      // A bullet's: the blade perks' block, deflect or parry (the game's
      // own ProcessBulletBlockAndDeflect ran here on our V).
      if AttackData.IsRangedOnly(data.GetAttackType()) {
        let what = data.HasFlag(hitFlag.WasBulletParried) ? "parried" : data.HasFlag(hitFlag.WasBulletDeflected) ? "deflected" : "blocked";
        let stamina = GameInstance.GetStatPoolsSystem(game).GetStatPoolValue(Cast<StatsObjectID>(player.GetEntityID()), gamedataStatPoolType.Stamina, true);
        TandemNative.LogDebug(s"shots: npc \(npc)'s shot at us \(what) by our V (stamina \(FloatToStringPrec(stamina, 1))%)");
      }
    }
  }

  // ---- one game computes each hit ----

  // A hit from a remote V's puppet (or, on the host, the copy of a car a
  // guest drives) that is not one of its strikes (host) nor another V's hit
  // forwarded to our V (AreaHit), nor a tick of what that hit put on our V
  // (PartnerFire.reds): an effect, an explosion, a collision, a
  // thrown object's copy (Throws.reds) that the V's own game computed
  // already and sends as strikes or AreaHit. Dropped, on every game.
  public static func IsRemoteComputed(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Bool {
    let instigator = hitEvent.attackData.GetInstigator();
    let system = TandemCombat.System(game);
    if !IsDefined(instigator) || !IsDefined(system) || system.You() == 0u {
      return false;
    }
    let id = instigator.GetEntityID();
    if system.PlayerOfPuppet(id) == 0u && (!TandemNative.IsHost() || system.PlayerOfCar(id) == 0u) {
      return false;
    }
    if system.IsForwardedHit(hitEvent) || TandemPartnerFire.TickOnUs(game, hitEvent) {
      return false;
    }
    // A blast of our own copy of a device, set off by that V (its puppet the
    // instigator: Devices.reds TandemDetonate): ours, as our device's. But
    // not on our own V: that V's game set its own copy off and says what it
    // did to ours (AreaHit, friendly fire on), or nothing (off).
    if TandemDevices.IsDeviceHit(hitEvent) {
      let player = GetPlayer(game);
      return IsDefined(player) && IsDefined(hitEvent.target) && hitEvent.target.GetEntityID() == player.GetEntityID();
    }
    // The game that runs the target replays the V's strikes on it: those
    // stand. An NPC's owner runs it (regions.md); the host runs the rest of
    // its world, but not a proxy of a guest's NPC.
    let target = IsDefined(hitEvent.target) ? hitEvent.target.GetEntityID() : EntityID();
    let runs = TandemOwn.Entity(game, target) || (TandemNative.IsHost() && !TandemOwn.IsProxy(game, target));
    let outcomes = system.Outcomes();
    return !runs || !IsDefined(outcomes) || !outcomes.IsStrike(hitEvent);
  }

  // Damage over time on our V. What put it there ran here as well: the
  // owner's hit on our V (PlayerHit, its attack's own effects), a shot
  // handed to our game, or the proxy's copy of a cloud or a fire on the
  // ground, whose ticks the owner's game keeps off our puppet.
  public static func TicksOnUs(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Bool {
    let player = GetPlayer(game);
    return IsDefined(player) && hitEvent.target == player && AttackData.IsDoT(hitEvent.attackData);
  }

  // Guest: a proxy's hit that the host did not send (a death explosion, an
  // effect running on the proxy, the copy of its grenade): the host's NPC is
  // the one that attacks, and its hits on our V come as PlayerHit (on other
  // NPCs they are the host's). Dropped; but for the shots the host asked our
  // game to fire from it at our V (Shots.reds), which are ours to decide.
  public static func IsProxyComputed(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Bool {
    let player = GetPlayer(game);
    if !IsDefined(player) || !IsDefined(hitEvent.target) {
      return false;
    }
    let system = TandemCombat.System(game);
    if !IsDefined(system) || system.You() == 0u || system.IsForwardedHit(hitEvent) {
      return false;
    }
    // Another game's NPC's strike on ours, made from our proxy of it: that
    // game computed it (TakeNpcStrike), and it plays here.
    let outcomes = system.Outcomes();
    if IsDefined(outcomes) && outcomes.IsStrike(hitEvent) {
      return false;
    }
    let shots = TandemShots.Of(game);
    if hitEvent.target.GetEntityID() == player.GetEntityID() && IsDefined(shots) && shots.IsSimulatedHit(hitEvent) {
      return false;
    }
    // A tick of what its NPC's hit left on our V (fire, poison), played by
    // our game alone: the owner sends none (ForwardsToPlayer).
    if TandemOutcomes.TicksOnUs(game, hitEvent) {
      return false;
    }
    let npcs = system.Npcs();
    let instigator = hitEvent.attackData.GetInstigator();
    let source = hitEvent.attackData.GetSource();
    return IsDefined(npcs) && ((IsDefined(instigator) && npcs.IsProxyEntity(instigator.GetEntityID())) || (IsDefined(source) && npcs.IsProxyEntity(source.GetEntityID())));
  }
}

// The host's limbs and wounds for every proxy (TandemOutcomes.OnDismember).
@wrapMethod(DismembermentComponent)
public final static func RequestDismemberment(obj: ref<GameObject>, bodyPart: gameDismBodyPart, woundType: gameDismWoundType, opt hitPosition: Vector4, opt isCritical: Bool, opt debrisPath: String, opt debrisStrength: Float) {
  if TandemOutcomes.KeepsLimbs(obj, s"request, part \(TandemOutcomes.PartIndex(bodyPart))") {
    return;
  }
  let outcomes = IsDefined(obj) ? TandemOutcomes.Of(obj.GetGame()) : null;
  if IsDefined(outcomes) && !outcomes.OnDismember(obj, bodyPart, woundType, hitPosition) {
    return;
  }
  wrappedMethod(obj, bodyPart, woundType, hitPosition, isCritical, debrisPath, debrisStrength);
}

// ---- host: a strike's hit skips every stage that computes damage ----
// (final.reds 84290 ProcessPipeline: PreProcess, Process, ProcessHitReaction,
// PostProcess; the guest's game ran the attacker's and the target's sides.)

@wrapMethod(DamageSystem)
private final func ModifyHitData(hitEvent: ref<gameHitEvent>) {
  let outcomes = TandemOutcomes.Of(GetGameInstance());
  if IsDefined(outcomes) && outcomes.IsStrike(hitEvent) {
    return;
  }
  // A hit another V took, shown on its puppet: that V's game ran its
  // target's side (dodge, armour, mitigation); nothing of it here.
  if TandemHitsTaken.IsShown(GetGameInstance(), hitEvent) {
    return;
  }
  wrappedMethod(hitEvent);
}

@wrapMethod(DamageSystem)
private final func Process(hitEvent: ref<gameHitEvent>, cache: ref<CacheData>) {
  let outcomes = TandemOutcomes.Of(GetGameInstance());
  if IsDefined(outcomes) && outcomes.IsStrike(hitEvent) {
    outcomes.ApplyStrike(hitEvent);
    return;
  }
  wrappedMethod(hitEvent, cache);
}

// The attack's status effects are the guest's (NpcEffect), its returned
// damage and poise too.
@wrapMethod(DamageSystem)
private final func PostProcess(hitEvent: ref<gameHitEvent>) {
  let outcomes = TandemOutcomes.Of(GetGameInstance());
  if IsDefined(outcomes) && outcomes.IsStrike(hitEvent) {
    return;
  }
  // A hit shown on another V's puppet (HitsTaken.reds): the attack's status
  // effects are that V's (StatusVisuals shows them), never the puppet's.
  if TandemHitsTaken.IsShown(GetGameInstance(), hitEvent) {
    return;
  }
  // Guest: a proxy's own hit puts no status effect on its target (a quick
  // melee's BaseStatusEffect.QuickMeleeStun on our V, arms-guest
  // 2026-12-05), nor returned damage on itself: the owner's hit and
  // NpcEffect do (combat::RunsProxyHitStage). A paired grab's blow keeps
  // them.
  if TandemOutcomes.IsProxyComputed(GetGameInstance(), hitEvent) && !TandemCombat.RunsProxyStage(GetGameInstance(), hitEvent, 2) {
    return;
  }
  wrappedMethod(hitEvent);
}

// Our V's hit on another V's puppet, friendly fire on: friendly or not, it
// goes on to DealDamages, where it is sent to that V's game. Off: vanilla
// drops it here, as a hit on any friend.
@wrapMethod(DamageSystem)
private final func CheckForQuickExit(hitEvent: ref<gameHitEvent>, cache: ref<CacheData>) -> Bool {
  let game = GetGameInstance();
  if IsDefined(hitEvent.attackData) && TandemCombat.PuppetPlayer(game, hitEvent.target) != 0u && TandemOutcomes.HurtsPartner(game, hitEvent) {
    hitEvent.attackData.AddFlag(hitFlag.FriendlyFire, n"tandem_friendly_fire");
  } else if IsDefined(hitEvent.attackData) && (TandemPartnerFire.TickOnUs(game, hitEvent) || TandemCombat.ProxyTick(game, hitEvent) != 0u) {
    // (An NPC's: as its hit, whatever our copy's attitude, PlayerHitEvent.)
    hitEvent.attackData.AddFlag(hitFlag.FriendlyFire, n"tandem_friendly_fire");
  }
  return wrappedMethod(hitEvent, cache);
}

// ---- a V keeps its limbs ----
// Vanilla's V cannot lose a limb or be crippled: PlayerPuppet has neither a
// HitReactionComponent nor a DismembermentComponent. A remote player's
// puppet is built on an NPC body, which has both, and no record field or
// stat turns them off (none in the 2.50 scripts). So every way in is shut
// for a V here: the hit reaction's wounds and dismemberment, the
// dismemberment requests and events (and their explosion and guts), and
// the crippled and dismembered status effects (Combat.reds).

@wrapMethod(HitReactionComponent)
protected final func ProcessWoundsAndDismemberment() {
  if TandemOutcomes.KeepsLimbs(this.GetOwner(), "hit reaction") {
    return;
  }
  wrappedMethod();
}

// The NPC's owner: another V's strike (its puppet the instigator) reacts on
// the zone it landed on, as on that V's game. Vanilla moves a melee hit on
// the chest or abdomen to the head for any attacker but the local player
// (NPC fights: HitReactionComponent.ProcessHitReactionZone), so a guest's
// blade, fist or arm cyberware on the torso played a head reaction here.
// job thread safe: reads the hit's instigator and our system's puppet list.
@wrapMethod(HitReactionComponent)
protected final func ProcessHitReactionZone(bodyPart: EHitReactionZone) -> EHitReactionZone {
  // Not `c ? … : null`: its null branch would release the wref's old object
  // as a strong reference (research re.md §13.406).
  let instigator: wref<GameObject> = null;
  if IsDefined(this.m_attackData) {
    instigator = this.m_attackData.GetInstigator();
  }
  let owner = this.GetOwner();
  if IsDefined(instigator) && IsDefined(owner) && TandemCombat.PuppetPlayer(owner.GetGame(), instigator) != 0u {
    return bodyPart;
  }
  return wrappedMethod(bodyPart);
}

@wrapMethod(DismembermentComponent)
protected cb func OnDismemberment(evt: ref<DismembermentEvent>) -> Bool {
  if TandemOutcomes.KeepsLimbs(this.GetEntity() as GameObject, "event") {
    return true;
  }
  return wrappedMethod(evt);
}

@wrapMethod(DismembermentComponent)
protected cb func OnDismembermentExplosion(evt: ref<DismembermentExplosionEvent>) -> Bool {
  if TandemOutcomes.KeepsLimbs(this.GetEntity() as GameObject, "explosion") {
    return true;
  }
  return wrappedMethod(evt);
}

@wrapMethod(DismembermentComponent)
protected cb func OnDismembermentDebris(evt: ref<DismembermentDebrisEvent>) -> Bool {
  if TandemOutcomes.KeepsLimbs(this.GetEntity() as GameObject, "debris") {
    return true;
  }
  return wrappedMethod(evt);
}

// ---- the Relic tree on the host (coop-perks.md §4) ----

// A guest's one-punch (Combat.reds marks it): its slow motion was theirs.
@wrapMethod(PlayerPuppet)
protected cb func OnSetSlowMoForOnePunchAttackEvent(evt: ref<SetSlowMoForOnePunchAttackEvent>) -> Bool {
  TandemNative.HookRan(n"Outcomes.PlayerPuppet.OnSetSlowMoForOnePunchAttackEvent");
  let outcomes = TandemOutcomes.Of(this.GetGame());
  if IsDefined(outcomes) && outcomes.DropsOnePunchSlowMo() {
    TandemNative.Log("outcomes: a guest's one-punch slow motion kept off our V");
    return true;
  }
  return wrappedMethod(evt);
}

// An instant dismemberment (the Relic's Mantis Blades): never on a V; on
// the NPC's owner, for another V's kill, the blood it puts on "the
// player's" screen (the local player, 321266) is not ours.
@wrapMethod(StatusEffectManagerComponent)
protected cb func OnStatusEffectApplied(evt: ref<ApplyStatusEffectEvent>) -> Bool {
  let owner = this.GetOwner();
  let dismember = IsDefined(evt.staticData) && evt.staticData.GameplayTagsContains(n"Dismember");
  if dismember && TandemOutcomes.KeepsLimbs(owner, s"instant dismemberment \(TandemNames.Of(evt.staticData.GetID()))") {
    return true;
  }
  let guests = dismember && TandemOutcomes.IsGuestsDismemberment(owner, evt.instigatorEntityID);
  let result = wrappedMethod(evt);
  if guests {
    let player = GetPlayer(owner.GetGame());
    if IsDefined(player) {
      GameObjectEffectHelper.StopEffectEvent(player, n"blood_onscreen");
    }
    TandemNative.Log(s"outcomes: a guest's instant dismemberment (\(TandemNames.Of(evt.staticData.GetID()))): no blood on our screen");
  }
  return result;
}
