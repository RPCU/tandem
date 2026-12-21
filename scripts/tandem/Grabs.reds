// A boss's grab of another player's V (docs/architecture/bosses.md, "A
// boss's grab"; research combat.md §13.413). The grab's sweep finds the
// Player collision layer alone (§13.234): our V's hit capsule, and the
// copy of it every puppet carries (Body.reds), off but while a boss of ours
// grabs at that puppet. The NPC's owner decides (combat::OwnersGrab): its
// own sweep finds the puppet or misses it as it would our V; one that
// landed puts our boss in its half of the finisher pair with the puppet
// (the engine's own: an NPC target is played as one) and is handed to that
// V's game (NpcShotAt, kShotAtMelee | kShotAtLanded), whose proxy makes it
// at its V: only a finisher there plays V's half (a first-person
// workspot), which the puppet here shows by the pose stream (fpp-poses.md,
// "A pair with an NPC"). One that missed is made on no game. Without the
// capsule (owner_grab = off, a puppet built without it, three misses in a
// row: never found) a grab is handed at once, as before (degradation
// "boss grab handed").
// The tick (Shots.Tick) runs all of it but HeldBy, which the damage
// pipeline reads from its jobs: fixed slots, written on the tick only.
public class TandemGrabs {
  private let m_game: GameInstance;
  private let m_ownerGrab: Bool;
  // The owner: grabs of ours at a puppet waiting for our sweep's word.
  private let m_npc: array<EntityID>;
  private let m_target: array<EntityID>;
  private let m_action: array<TweakDBID>;
  private let m_since: array<Float>;
  private let m_landed: array<Bool>;
  // Puppets whose capsule we put on, and when the others were last put off.
  private let m_armed: array<EntityID>;
  private let m_idleAt: Float;
  // This session's grabs in a row that missed.
  private let m_misses: Int32;
  // "boss grab handed" registered (or chosen).
  private let m_handed: Bool;
  // The pairs a grab of ours that landed holds: the puppet, our NPC, since
  // when. Fixed slots (HeldSlots()), written on the tick, read by the damage
  // pipeline's jobs (HeldBy).
  private let m_heldPuppet: array<EntityID>;
  private let m_heldBy: array<EntityID>;
  private let m_heldSince: array<Float>;
  // A grab its owner decided, made by our proxy at our V: watched until our
  // V is in its half (any workspot), until m_watchUntil.
  private let m_watchNpc: Uint32;
  private let m_watchUntil: Float;
  // The grab that holds our V (its NPC, since when), until V leaves its
  // workspot: how it let V go is said (boss-grab-owner 2026-12-21: no blow
  // came on our game, and our V was left down at 0 health for the next
  // scenarios).
  private let m_pairNpc: Uint32;
  private let m_pairSince: Float;

  public static func HeldSlots() -> Int32 {
    return 8;
  }

  // How long our V may take to be in a decided grab's half.
  public static func WatchSeconds() -> Float {
    return 2.5;
  }

  // The longest a pair of ours holds a puppet (its blows): past it, over.
  public static func HeldSeconds() -> Float {
    return 20.0;
  }

  // Before Shots() publishes it: the slots exist before a job reads them.
  public func Start(game: GameInstance) -> Void {
    this.m_game = game;
    this.m_ownerGrab = NotEquals(TandemNative.Setting("owner_grab"), "off");
    ArrayResize(this.m_heldPuppet, TandemGrabs.HeldSlots());
    ArrayResize(this.m_heldBy, TandemGrabs.HeldSlots());
    ArrayResize(this.m_heldSince, TandemGrabs.HeldSlots());
    let none = EntityID.FromHash(0ul);
    let i = 0;
    while i < ArraySize(this.m_heldPuppet) {
      this.m_heldPuppet[i] = none;
      this.m_heldBy[i] = none;
      this.m_heldSince[i] = 0.0;
      i += 1;
    }
    if !this.m_ownerGrab {
      this.m_handed = true;
      TandemDegraded.Chosen("boss grab handed", "tandem.ini owner_grab = off");
    }
  }

  // Every frame (Shots.Tick): what the AI's attacks (Threats.reds) and the
  // damage pipeline (OwnsHit) queued, then each grab still waiting.
  public func Tick(system: ref<TandemSystem>, now: Float) -> Void {
    let attacks = TandemFight.TakeHandedAttacks();
    for attack in attacks {
      if attack.landed {
        this.Landed(attack);
      } else {
        this.Started(attack, system, now);
      }
    }
    let i = ArraySize(this.m_npc) - 1;
    while i >= 0 {
      if !this.m_landed[i] && this.Paired(this.m_npc[i], this.m_target[i]) {
        this.m_landed[i] = true;
      }
      let step = TandemCombatRules.OwnersGrab(true, this.m_landed[i], now - this.m_since[i]);
      if step != 1 {
        this.Decide(i, step == 0, system, now);
        ArrayErase(this.m_npc, i);
        ArrayErase(this.m_target, i);
        ArrayErase(this.m_action, i);
        ArrayErase(this.m_since, i);
        ArrayErase(this.m_landed, i);
      }
      i -= 1;
    }
    this.Disarm(system, now);
    this.EndPairs(now);
    this.Watched(now);
  }

  // A grab of ours starts at a puppet: armed for our sweep, or handed at
  // once when the puppet's capsule cannot decide it.
  private func Started(attack: TandemHandedAttack, system: ref<TandemSystem>, now: Float) -> Void {
    let player = system.PlayerOfPuppet(attack.target);
    let npc = TandemOwn.Entity(this.m_game, attack.npc) ? system.SharedNpcOf(attack.npc) : 0u;
    if player == 0u || npc == 0u || this.Pending(attack.npc, attack.target) >= 0 {
      return;
    }
    let capsule = TandemBodies.Capsule(GameInstance.FindEntityByID(this.m_game, attack.target));
    if !TandemCombatRules.OwnerDecidesGrab(this.m_ownerGrab, IsDefined(capsule), this.m_misses) {
      this.SayHanded(player, IsDefined(capsule));
      this.Send(player, npc, attack.action, false);
      return;
    }
    capsule.Toggle(true);
    TandemNative.LogDebug(s"grabs: player \(player)'s capsule on (enabled \(capsule.IsEnabled())), npc \(npc) \(this.Gap(attack.npc, attack.target)) m from the puppet");
    if !ArrayContains(this.m_armed, attack.target) {
      ArrayPush(this.m_armed, attack.target);
    }
    ArrayPush(this.m_npc, attack.npc);
    ArrayPush(this.m_target, attack.target);
    ArrayPush(this.m_action, attack.action);
    ArrayPush(this.m_since, now);
    ArrayPush(this.m_landed, false);
    TandemNative.LogDebug(s"grabs: npc \(npc)'s \(TandemNames.Of(attack.action)) at player \(player)'s puppet: its capsule on, our sweep decides");
  }

  // Its hit found the puppet's capsule (OwnsHit, the damage pipeline).
  private func Landed(attack: TandemHandedAttack) -> Void {
    let i = this.Pending(attack.npc, attack.target);
    if i >= 0 {
      this.m_landed[i] = true;
    }
  }

  // Our NPC in its finisher pair since its grab at the puppet started: the
  // grab's sweep found the puppet. The finisher executor queues the pair on
  // the attacker and no hit of the grab's effect reaches the damage
  // pipeline (boss-grab-owner, 2026-12-21: "MyAttackHit" and the boss in
  // WorkspotStatus.SyncAnimation 0.1 s after the capsule went on, only the
  // pair's damage_over_time hits on the puppet, and the grab judged missed).
  // Or both in a workspot, beside each other (Bosses.reds Paired's own
  // test): the Animals' boss's grab put her and the puppet in its pair
  // 0.06 s after it started, with no SyncAnimation, and was judged missed
  // while she played it with the puppet for 13 s (boss-animals 2026-12-21).
  private func Paired(npc: EntityID, target: EntityID) -> Bool {
    let body = GameInstance.FindEntityByID(this.m_game, npc) as GameObject;
    let puppet = GameInstance.FindEntityByID(this.m_game, target) as GameObject;
    if !IsDefined(body) || !IsDefined(puppet) {
      return false;
    }
    let spots = GameInstance.GetWorkspotSystem(this.m_game);
    let held = spots.IsActorInWorkspot(puppet);
    let synced = StatusEffectSystem.ObjectHasStatusEffect(body, t"WorkspotStatus.SyncAnimation");
    let paired = held && spots.IsActorInWorkspot(body) && Vector4.Distance(body.GetWorldPosition(), puppet.GetWorldPosition()) < TandemBossRules.PairedWithin();
    if !synced && !paired {
      return false;
    }
    TandemNative.Log(s"grabs: npc \(EntityID.ToDebugStringDecimal(npc)) in its finisher pair (WorkspotStatus.SyncAnimation \(synced); the puppet in a workspot \(held)): its grab found the puppet");
    return true;
  }

  // How far our NPC stands from the puppet (-1: either gone).
  private func Gap(npc: EntityID, target: EntityID) -> Float {
    let a = GameInstance.FindEntityByID(this.m_game, npc) as GameObject;
    let b = GameInstance.FindEntityByID(this.m_game, target) as GameObject;
    if !IsDefined(a) || !IsDefined(b) {
      return -1.0;
    }
    return Vector4.Distance(a.GetWorldPosition(), b.GetWorldPosition());
  }

  private func Pending(npc: EntityID, target: EntityID) -> Int32 {
    let i = 0;
    while i < ArraySize(this.m_npc) {
      if this.m_npc[i] == npc && this.m_target[i] == target {
        return i;
      }
      i += 1;
    }
    return -1;
  }

  // Landed: held here, handed to that V's game. Missed: made nowhere.
  private func Decide(i: Int32, landed: Bool, system: ref<TandemSystem>, now: Float) -> Void {
    let player = system.PlayerOfPuppet(this.m_target[i]);
    let npc = system.SharedNpcOf(this.m_npc[i]);
    if landed {
      this.m_misses = 0;
      this.Hold(this.m_target[i], this.m_npc[i], now);
      if player != 0u && npc != 0u {
        this.Send(player, npc, this.m_action[i], true);
      }
      TandemNative.Log(s"grabs: npc \(npc)'s grab landed on player \(player)'s puppet here: our boss plays its half with the puppet, their game plays their V's");
      return;
    }
    this.m_misses += 1;
    let capsule = TandemBodies.Capsule(GameInstance.FindEntityByID(this.m_game, this.m_target[i]));
    let enabled = IsDefined(capsule) && capsule.IsEnabled();
    TandemNative.Log(s"grabs: npc \(npc)'s grab missed player \(player)'s puppet here (\(this.m_misses) in a row): made on no game (its capsule enabled \(enabled), the npc \(this.Gap(this.m_npc[i], this.m_target[i])) m from it)");
    if !TandemCombatRules.OwnerDecidesGrab(this.m_ownerGrab, true, this.m_misses) {
      this.SayHanded(player, true);
    }
  }

  private func Send(player: Uint32, npc: Uint32, action: TweakDBID, landed: Bool) -> Void {
    TandemNative.SendShotAt(player, npc, action, TDBID.None(), 0.0, 0, 1.0, landed ? 12 : 4);
    TandemNative.LogDebug(s"shots: npc \(npc)'s \(TandemNames.Of(action)) at player \(player) handed to their game (\(landed ? "it landed on their puppet here" : "not decided here"))");
  }

  private func SayHanded(player: Uint32, capsule: Bool) -> Void {
    if this.m_handed {
      return;
    }
    this.m_handed = true;
    let why = capsule ? s"\(this.m_misses) grabs in a row missed player \(player)'s puppet: its capsule is not found" : s"player \(player)'s puppet carries no hit capsule of our V";
    TandemDegraded.State("boss grab handed", why);
  }

  // A pair of ours holds the puppet: in a free slot, or the oldest one's.
  private func Hold(puppet: EntityID, npc: EntityID, now: Float) -> Void {
    if ArraySize(this.m_heldSince) == 0 {
      return;
    }
    let pick = 0;
    let i = 0;
    while i < ArraySize(this.m_heldSince) {
      if this.m_heldSince[i] < this.m_heldSince[pick] {
        pick = i;
      }
      i += 1;
    }
    this.m_heldPuppet[pick] = puppet;
    this.m_heldBy[pick] = npc;
    this.m_heldSince[pick] = now;
  }

  // A pair is over once our boss is out of its workspot (after a second),
  // or past HeldSeconds().
  private func EndPairs(now: Float) -> Void {
    let spots = GameInstance.GetWorkspotSystem(this.m_game);
    let none = EntityID.FromHash(0ul);
    let i = 0;
    while i < ArraySize(this.m_heldSince) {
      if this.m_heldSince[i] > 0.0 {
        let age = now - this.m_heldSince[i];
        let npc = GameInstance.FindEntityByID(this.m_game, this.m_heldBy[i]) as GameObject;
        let out = !IsDefined(npc) || !spots.IsActorInWorkspot(npc);
        if age > TandemGrabs.HeldSeconds() || (age > 1.0 && out) {
          TandemNative.LogDebug(s"grabs: our npc's pair with a puppet is over after \(age) s");
          this.m_heldPuppet[i] = none;
          this.m_heldBy[i] = none;
          this.m_heldSince[i] = 0.0;
        }
      }
      i += 1;
    }
  }

  // A pair of ours holds this puppet, or a grab of ours at it waits for
  // our sweep's word (Bosses.reds Paired: no fallback then; the pair a
  // grab begins can come on a tick before Tick sees it, boss-animals
  // 2026-12-21).
  public func Ours(puppet: EntityID) -> Bool {
    return ArrayContains(this.m_target, puppet) || this.Holds(puppet);
  }

  // Our pair holds this puppet (Bosses.reds Paired: no fallback then).
  public func Holds(puppet: EntityID) -> Bool {
    let i = 0;
    while i < ArraySize(this.m_heldPuppet) {
      if this.m_heldSince[i] > 0.0 && this.m_heldPuppet[i] == puppet {
        return true;
      }
      i += 1;
    }
    return false;
  }

  // job thread safe: it reads fixed slots the tick writes, never resized
  public func HeldBy(puppet: EntityID, npc: EntityID) -> Bool {
    let i = 0;
    while i < ArraySize(this.m_heldPuppet) {
      if this.m_heldSince[i] > 0.0 && this.m_heldPuppet[i] == puppet && this.m_heldBy[i] == npc {
        return true;
      }
      i += 1;
    }
    return false;
  }

  // Capsules on only while a grab of ours waits on them: the armed ones
  // done with, at once; every puppet's, each second (a body comes with it
  // on, and every game has the others' puppets).
  private func Disarm(system: ref<TandemSystem>, now: Float) -> Void {
    let i = ArraySize(this.m_armed) - 1;
    while i >= 0 {
      let id = this.m_armed[i];
      if !ArrayContains(this.m_target, id) {
        let capsule = TandemBodies.Capsule(GameInstance.FindEntityByID(this.m_game, id));
        if IsDefined(capsule) {
          capsule.Toggle(false);
        }
        ArrayErase(this.m_armed, i);
      }
      i -= 1;
    }
    if now - this.m_idleAt < 1.0 && now >= this.m_idleAt {
      return;
    }
    this.m_idleAt = now;
    let players = system.PuppetPlayers();
    for p in players {
      let body = system.PuppetOf(p);
      let capsule = TandemBodies.Capsule(body);
      if IsDefined(capsule) && capsule.IsEnabled() && !ArrayContains(this.m_armed, body.GetEntityID()) {
        capsule.Toggle(false);
      }
    }
  }

  // ---- the V grabbed ----

  // A grab its owner decided (kShotAtLanded), made by our proxy at our V
  // (Shots.reds Grab).
  public func Watch(npc: Uint32, now: Float) -> Void {
    this.m_watchNpc = npc;
    this.m_watchUntil = now + TandemGrabs.WatchSeconds();
  }

  // Our V out of the pair a grab held it in: its health and life then.
  private func LetGo(now: Float) -> Void {
    let player = GetPlayer(this.m_game);
    if this.m_pairNpc == 0u || !IsDefined(player) || GameInstance.GetWorkspotSystem(this.m_game).IsActorInWorkspot(player) {
      return;
    }
    let health = GameInstance.GetStatPoolsSystem(this.m_game).GetStatPoolValue(Cast<StatsObjectID>(player.GetEntityID()), gamedataStatPoolType.Health, true);
    let psm = GameInstance.GetBlackboardSystem(this.m_game).GetLocalInstanced(player.GetEntityID(), GetAllBlackboardDefs().PlayerStateMachine);
    let vitals = IsDefined(psm) ? psm.GetInt(GetAllBlackboardDefs().PlayerStateMachine.Vitals) : -1;
    TandemNative.Log(s"grabs: npc \(this.m_pairNpc)'s pair let our V go after \(FloatToStringPrec(now - this.m_pairSince, 1)) s: health \(RoundF(health)) %, vitals \(vitals), dead \(player.IsDead())");
    this.m_pairNpc = 0u;
  }

  private func Watched(now: Float) -> Void {
    this.LetGo(now);
    if this.m_watchNpc == 0u {
      return;
    }
    let player = GetPlayer(this.m_game);
    if IsDefined(player) && GameInstance.GetWorkspotSystem(this.m_game).IsActorInWorkspot(player) {
      TandemNative.Log(s"grabs: npc \(this.m_watchNpc)'s grab, decided on its owner's game, holds our V");
      this.m_pairNpc = this.m_watchNpc;
      this.m_pairSince = now;
      this.m_watchNpc = 0u;
      return;
    }
    if now >= this.m_watchUntil {
      TandemDegraded.Fallback("boss grab missed", s"npc \(this.m_watchNpc)'s grab, decided on its owner's game, missed our V here");
      this.m_watchNpc = 0u;
    }
  }

  // The damage pipeline (its jobs), a hit on a remote V's puppet: a grab of
  // ours that found its capsule (queued: the tick hands it over) or a blow
  // of the pair it holds (that V's game deals its own pair's blows:
  // Combat.reds PairedBlow). Neither is sent as a hit.
  // job thread safe: it reads the hit and fixed slots, and queues (a native)
  public static func OwnsHit(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Bool {
    let by = hitEvent.attackData.GetInstigator();
    let target = hitEvent.target;
    if !IsDefined(by) || !IsDefined(target) {
      return false;
    }
    let definition = hitEvent.attackData.GetAttackDefinition();
    // No conditional's null into a wref (re.md §13.406).
    let record: wref<Attack_Record> = null;
    if IsDefined(definition) {
      record = definition.GetRecord();
    }
    let effect = record as Attack_GameEffect_Record;
    if !IsDefined(effect) {
      TandemNative.LogDebug(s"grabs: a hit by \(EntityID.ToDebugStringDecimal(by.GetEntityID())) on puppet \(EntityID.ToDebugStringDecimal(target.GetEntityID())): attack \(IsDefined(record) ? TandemNames.Of(record.GetID()) : "none"), no game effect");
    }
    if IsDefined(effect) {
      let grab = TandemCombatRules.OnlyTargetsGameLands(effect.EffectName(), effect.EffectTag());
      // Which effect's hits reach a puppet (boss-grab-owner: a grab of ours
      // missed with its capsule on, 2026-12-21; whether its hit came at all).
      TandemNative.LogDebug(s"grabs: a hit by \(EntityID.ToDebugStringDecimal(by.GetEntityID())) on puppet \(EntityID.ToDebugStringDecimal(target.GetEntityID())): effect \(NameToString(effect.EffectName())) \(NameToString(effect.EffectTag())) (a grab \(grab))");
      if grab {
        TandemFight.QueueGrabLanded(by.GetEntityID(), target.GetEntityID());
        return true;
      }
    }
    let shots = TandemShots.Of(game);
    let grabs = IsDefined(shots) ? shots.Grabs() : null;
    return IsDefined(grabs) && grabs.HeldBy(target.GetEntityID(), by.GetEntityID());
  }
}
