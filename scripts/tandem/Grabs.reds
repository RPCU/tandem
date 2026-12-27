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
  // Each pair's V seen in its half on its game (Activities Busy): written
  // on the tick (EndPairs), read there only.
  private let m_heldHalf: array<Bool>;
  // A grab its owner decided, made by our proxy at our V: watched until our
  // V is in its half (any workspot), until m_watchUntil.
  private let m_watchNpc: Uint32;
  private let m_watchUntil: Float;
  // The last NPC whose grab its owner decided at us (kept after its pair:
  // OwnersPair).
  private let m_decidedNpc: Uint32;
  // Our V in a boss's pair: the NPC whose grab its owner decided (0: none),
  // since when, and whether we asked it out (Pair).
  private let m_pairNpc: Uint32;
  private let m_pairSince: Float;
  private let m_pairOut: Bool;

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
    ArrayResize(this.m_heldHalf, TandemGrabs.HeldSlots());
    let none = EntityID.FromHash(0ul);
    let i = 0;
    while i < ArraySize(this.m_heldPuppet) {
      this.m_heldPuppet[i] = none;
      this.m_heldBy[i] = none;
      this.m_heldSince[i] = 0.0;
      this.m_heldHalf[i] = false;
      i += 1;
    }
    if !this.m_ownerGrab {
      this.m_handed = true;
      TandemDegraded.Chosen("boss grab handed", "tandem.ini owner_grab = off");
    }
  }

  // Every frame (Shots.Tick): what the AI's attacks (Threats.reds) and the
  // damage pipeline (PairHit) queued, then each grab still waiting.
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
    this.EndPairs(system, now);
    this.Watched(system, now);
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

  // Its hit found the puppet's capsule (PairHit, the damage pipeline).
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
    this.m_heldHalf[pick] = false;
  }

  // A pair is over once our boss is out of its workspot, or once the
  // puppet's game is done with it (combat::OwnersPairEnd: that V down or
  // out, out of its half, its half never begun, past HeldSeconds()): our
  // boss then taken out of its half, the workspot's own way out. Left in
  // it, Cerberus stood 28-37 s in its finisher after the partner's V was
  // out, its senses off, so the partner put by it was never seen
  // (boss-cerberus 2026-12-21).
  // script logic: it gathers the engine's word (the workspot, the puppet's
  // player's life and activity) for combat::OwnersPairEnd, and acts.
  private func EndPairs(system: ref<TandemSystem>, now: Float) -> Void {
    let spots = GameInstance.GetWorkspotSystem(this.m_game);
    let none = EntityID.FromHash(0ul);
    let activities = system.Activities();
    let i = 0;
    while i < ArraySize(this.m_heldSince) {
      if this.m_heldSince[i] > 0.0 {
        let age = now - this.m_heldSince[i];
        let npc = GameInstance.FindEntityByID(this.m_game, this.m_heldBy[i]) as GameObject;
        let inSpot = IsDefined(npc) && spots.IsActorInWorkspot(npc);
        let player = system.PlayerOfPuppet(this.m_heldPuppet[i]);
        let up = player == 0u || TandemNative.RemoteLife(player) == 0;
        let inHalf = player != 0u && IsDefined(activities) && activities.Busy(player);
        if inHalf {
          this.m_heldHalf[i] = true;
        }
        let end = TandemCombatRules.OwnersPairEnd(age, inSpot, up, this.m_heldHalf[i], inHalf);
        if end != 0 {
          let puppet = GameInstance.FindEntityByID(this.m_game, this.m_heldPuppet[i]) as GameObject;
          let left = end != 1 && TandemGrabs.OutOfHalf(this.m_game, puppet);
          if end != 1 && inSpot {
            spots.StopNpcInWorkspot(npc);
          }
          TandemNative.Log(s"grabs: our npc's pair with player \(player)'s puppet is over after \(FloatToStringPrec(age, 1)) s: \(TandemGrabs.PairEndName(end))\(end != 1 && inSpot ? ", our npc taken out of its workspot" : "")\(left ? ", the puppet out of its own" : "")");
          system.NotePaired(player);
          this.m_heldPuppet[i] = none;
          this.m_heldBy[i] = none;
          this.m_heldSince[i] = 0.0;
          this.m_heldHalf[i] = false;
        }
      }
      i += 1;
    }
  }

  // The puppet out of its half of the pair, before our boss is out of its: left
  // in it, it played on alone for 7 s and the pair's controller stayed on its
  // body, frozen until its V was up again and a new one built (boss-cerberus,
  // boss-grab-owner, 2026-12-27). True: it was in it.
  public static func OutOfHalf(game: GameInstance, puppet: ref<GameObject>) -> Bool {
    let spots = GameInstance.GetWorkspotSystem(game);
    if !IsDefined(puppet) || !spots.IsActorInWorkspot(puppet) {
      return false;
    }
    spots.StopNpcInWorkspot(puppet);
    return true;
  }

  // combat::PairEnd's names, for the log.
  public static func PairEndName(end: Int32) -> String {
    let names = ["holds", "our npc out of its workspot", "their V down or out", "their V out of its half", "their V's half never began", "past the longest pair"];
    return end >= 0 && end < ArraySize(names) ? names[end] : s"end \(end)";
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
    this.m_decidedNpc = npc;
    this.m_watchUntil = now + TandemGrabs.WatchSeconds();
  }

  // Our V in a boss's pair (in a workspot, playing its sync animation):
  // since when, and the NPC whose grab its owner decided (0: a pair played
  // here alone). Taken out of it when combat::LeavesPair says (no longer
  // up, the owner's NPC out of its workspot, past 20 s); how it left is
  // said once.
  // script logic: it gathers the engine's word (the workspot, the revive,
  // the owner's NpcAnim) for combat::LeavesPair, which decides, and acts.
  private func Pair(system: ref<TandemSystem>, now: Float) -> Void {
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    let spots = GameInstance.GetWorkspotSystem(this.m_game);
    let inSpot = spots.IsActorInWorkspot(player);
    let info = inSpot ? spots.GetExtendedInfo(player) : null;
    let paired = IsDefined(info) && info.playingSyncAnim;
    if !paired {
      if this.m_pairSince > 0.0 {
        this.SayLetGo(player, now, inSpot ? "its pair over, still in a workspot" : "out of the pair's workspot");
      }
      return;
    }
    if this.m_pairSince <= 0.0 {
      this.m_pairSince = now;
    }
    let revive = system.Revive();
    let up = !IsDefined(revive) || !revive.IsDown();
    let npcs = system.Npcs();
    let anims = IsDefined(npcs) ? npcs.Anims() : null;
    let ownerIn = this.m_pairNpc != 0u && IsDefined(anims) && anims.OwnerInWorkspot(this.m_pairNpc);
    if this.m_pairOut || !TandemCombatRules.LeavesPair(now - this.m_pairSince, up, this.m_pairNpc != 0u, ownerIn) {
      return;
    }
    this.m_pairOut = true;
    spots.StopInDevice(player);
    let shed = TandemGrabs.ShedVictimEffects(player);
    let why = !up ? "our V is no longer up" : this.m_pairNpc != 0u && !ownerIn ? "its owner's NPC is out of its workspot" : "past the longest pair";
    TandemNative.Log(s"grabs: our V taken out of its pair (npc \(this.m_pairNpc), \(FloatToStringPrec(now - this.m_pairSince, 1)) s): \(why); \(shed) grab effect(s) off it");
  }

  // Our V out of the pair: its health and life then.
  private func SayLetGo(player: ref<PlayerPuppet>, now: Float, how: String) -> Void {
    let health = GameInstance.GetStatPoolsSystem(this.m_game).GetStatPoolValue(Cast<StatsObjectID>(player.GetEntityID()), gamedataStatPoolType.Health, true);
    let psm = GameInstance.GetBlackboardSystem(this.m_game).GetLocalInstanced(player.GetEntityID(), GetAllBlackboardDefs().PlayerStateMachine);
    let vitals = IsDefined(psm) ? psm.GetInt(GetAllBlackboardDefs().PlayerStateMachine.Vitals) : -1;
    TandemNative.Log(s"grabs: npc \(this.m_pairNpc)'s pair let our V go after \(FloatToStringPrec(now - this.m_pairSince, 1)) s (\(how)): health \(RoundF(health)) %, vitals \(vitals), dead \(player.IsDead())");
    this.m_pairNpc = 0u;
    this.m_pairSince = 0.0;
    this.m_pairOut = false;
  }

  // The effects a boss's grab puts on its victim that outlive the pair on
  // a V that gets up: Cerberus's (CerberusGrabAttackEffect01 and Back,
  // no duration, a stat group of Health x0 and ForceKill: vanilla's V dies
  // under it; a co-op V got up with 0 points under a full bar, every hit a
  // kill, boss-cerberus 2026-12-21), the animals' boss's and Sasquatch's
  // (SasquatchGrabAttackEffect, its blows), and the TakedownsUnequipWeapons
  // Cerberus's two grab attacks put beside their effect (9999 s): in a
  // workspot it keeps V's hands empty (TemporaryUnequipDecisions, final.reds
  // 2.50:545455), and a seat is one: a V that got up after the grab drew
  // nothing from any seat for the rest of the game (pair-car-gunfight after
  // boss-grab-owner, 2026-12-21). Its only other source is Kurt's behaviour
  // in his scene (ForceKurtStatusEffect), where no V goes down. Taken off
  // as the pair lets our V go, as it gets up and at a test reset: how many
  // were on.
  public static func ShedVictimEffects(player: ref<PlayerPuppet>) -> Int32 {
    if !IsDefined(player) {
      return 0;
    }
    let effects = [t"BaseStatusEffect.CerberusGrabAttackEffect01", t"BaseStatusEffect.CerberusGrabAttackEffectBack", t"BaseStatusEffect.ForceKill", t"BaseStatusEffect.SasquatchGrabAttackEffect", t"BaseStatusEffect.TakedownsUnequipWeapons"];
    let shed = 0;
    for effect in effects {
      if StatusEffectSystem.ObjectHasStatusEffect(player, effect) {
        StatusEffectHelper.RemoveStatusEffect(player, effect);
        shed += 1;
      }
    }
    return shed;
  }

  // A grab its owner decided holds our V (or is about to): its proxy's own
  // blows are dropped, the owner's come as hits (combat::KeepsPairBlow).
  // job thread safe: it reads two fields the tick writes
  public func Decided(npc: Uint32) -> Bool {
    return npc != 0u && (npc == this.m_pairNpc || npc == this.m_watchNpc);
  }

  // The NPC whose grab its owner decided at us, still in that pair's
  // workspot over there (its NpcAnim) while the pair does not hold our V
  // here (Decided: false): the grab missed our V here, or our V left the
  // pair (combat::PairBlow drops its blows).
  // job thread safe: it reads a field the tick writes and the NPCs' animation state
  public func OwnersPair(npc: Uint32) -> Bool {
    if npc == 0u || npc != this.m_decidedNpc || this.Decided(npc) {
      return false;
    }
    let system = GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"TandemSystem") as TandemSystem;
    let npcs = IsDefined(system) ? system.Npcs() : null;
    let anims = IsDefined(npcs) ? npcs.Anims() : null;
    return IsDefined(anims) && anims.OwnerInWorkspot(npc);
  }

  private func Watched(system: ref<TandemSystem>, now: Float) -> Void {
    this.Pair(system, now);
    if this.m_watchNpc == 0u {
      return;
    }
    let player = GetPlayer(this.m_game);
    if IsDefined(player) && GameInstance.GetWorkspotSystem(this.m_game).IsActorInWorkspot(player) {
      TandemNative.Log(s"grabs: npc \(this.m_watchNpc)'s grab, decided on its owner's game, holds our V");
      this.m_pairNpc = this.m_watchNpc;
      this.m_watchNpc = 0u;
      return;
    }
    if now >= this.m_watchUntil {
      TandemDegraded.Fallback("boss grab missed", s"npc \(this.m_watchNpc)'s grab, decided on its owner's game, missed our V here");
      this.m_watchNpc = 0u;
    }
  }

  // The damage pipeline (its jobs), a hit on a remote V's puppet, as a
  // pair of ours sees it (combat::OwnersPairHit): 1 a grab of ours that
  // found its capsule (queued: the tick hands it over; never sent as a hit),
  // 2 a blow of the pair it holds (sent to that V's game as a hit, damage
  // over time too: the owner decides the pair's blows), 0 neither.
  // job thread safe: it reads the hit and fixed slots, and queues (a native)
  public static func PairHit(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Int32 {
    let by = hitEvent.attackData.GetInstigator();
    let target = hitEvent.target;
    if !IsDefined(by) || !IsDefined(target) {
      return 0;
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
    let grab = false;
    if IsDefined(effect) {
      grab = TandemCombatRules.OnlyTargetsGameLands(effect.EffectName(), effect.EffectTag());
    }
    let shots = TandemShots.Of(game);
    let grabs = IsDefined(shots) ? shots.Grabs() : null;
    let held = IsDefined(grabs) && grabs.HeldBy(target.GetEntityID(), by.GetEntityID());
    let kind = TandemCombatRules.OwnersPairHit(grab, held);
    if IsDefined(effect) {
      // Which effect's hits reach a puppet (boss-grab-owner: a grab of ours
      // missed with its capsule on, 2026-12-21; whether its hit came at all).
      TandemNative.LogDebug(s"grabs: a hit by \(EntityID.ToDebugStringDecimal(by.GetEntityID())) on puppet \(EntityID.ToDebugStringDecimal(target.GetEntityID())): effect \(NameToString(effect.EffectName())) \(NameToString(effect.EffectTag())) (a grab \(grab), our pair's blow \(kind == 2))");
    }
    if kind == 1 {
      TandemFight.QueueGrabLanded(by.GetEntityID(), target.GetEntityID());
    }
    return kind;
  }
}
