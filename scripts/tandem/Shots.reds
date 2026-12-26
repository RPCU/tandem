// NPC shots at a guest's V (docs/ARCHITECTURE.md, authority table: "NPC
// shots at a V"). The host's NPC decides to fire: when, at whom, with which
// weapon and attack, and its AI's time-between-hits coefficient. The guest's
// game fires that shot from its proxy of the NPC at its own V and simulates
// it: its own miss rules (TargetShootComponent.HandleBeingShot, the
// player-side "time between hits", final.reds:173757), the weapon's spread,
// the bullet or the slow projectile (under a time bubble or its own
// Sandevistan) that its V can see and dodge, and the hit on its V with the
// damage split's target side as for any hit. So dodging under slow motion is
// single player's. The host no longer decides those hits (SimulatedByGuest)
// and shows the guest's report on the puppet (Reported).
//
// Melee and everything that is not shot (explosions, area attacks) stays
// the host's, sent as PlayerHit (Combat.reds). Cheating is out of scope:
// players trust each other's game in co-op among friends.

// AIWeapon.Fire and the shooting action's update run inside each NPC's
// behaviour, on the AI's job threads, several NPCs at once, beside the
// tick: what they keep here is in fixed slots (Start sizes them once, an
// empty slot holds no entity, nothing resizes them after), never pushed or
// erased. Two NPCs' shots erasing from one array at once crashed a guest
// (soak-guest 2026-12-06: the erase shifted past the array the other had
// shrunk; research engine/combat.md §13.226). Two writers on one slot lose
// or mix a record: a probe line, one announced shot, one proxy's brain put
// off a tick later.
public class TandemShots {
  private let m_game: GameInstance;
  // Host: the shots announced to guests, so their hits on the puppet are
  // left to that guest (shooter, guest, when, and when a guided one:
  // InFlight): one slot per shooter and guest, a ring of AnnouncedSlots(),
  // written by AIWeapon.Fire (job threads), read by the damage pipeline.
  private let m_announcedBy: array<EntityID>;
  private let m_announcedAt: array<Uint32>;
  private let m_announcedTime: array<Float>;
  private let m_announcedGuided: array<Float>;
  private let m_announcedNext: Int32;
  // Guest: shots waiting for their proxy's weapon to be in its hand.
  private let m_waiting: array<TandemShotAt>;
  private let m_waitingSince: array<Float>;
  // Guest: the time factor and catch-up of shots fired from a proxy just
  // now (their projectiles take it as they are set up), and projectiles
  // still catching up.
  private let m_firedBy: array<EntityID>;
  private let m_firedFactor: array<Float>;
  private let m_firedBoost: array<Float>;
  private let m_firedBoostSeconds: array<Float>;
  private let m_firedTime: array<Float>;
  private let m_boosted: array<wref<ItemObject>>;
  private let m_boostUntil: array<Float>;
  private let m_boostFactor: array<Float>;
  // The once-only lines said (Once): slots (LoggedSlots()), a ring.
  private let m_logged: array<CName>;
  private let m_loggedNext: Int32;
  private let m_handed: Bool;
  // The proxies given the shot's weapon, and when: each given once, then
  // its spawn is waited for (giving again every frame removed the one still
  // spawning: RemoveItemFromSlot destroys a pending spawn). Per proxy: two
  // empty-handed ones firing at us each get theirs.
  private let m_givenTo: array<EntityID>;
  private let m_givenAt: array<Float>;
  // Guest: why the last shot is still waiting, and the shots fired.
  private let m_waitingFor: String;
  private let m_fired: Int32;
  // Of those, the smart guns' guided rounds (kShotAtTracked).
  private let m_guided: Int32;
  // Of those, the ones our game's time between hits let land (the rest
  // are aimed to miss).
  private let m_decidedHits: Int32;
  // Guest: the proxies that fired at us lately, and when: their bullets'
  // hits on our V are ours to apply (IsSimulatedHit, the damage pipeline),
  // whatever flight time. Slots (RecentSlots()), written on the tick only.
  private let m_recentBy: array<EntityID>;
  private let m_recentAt: array<Float>;
  private let m_recentGuided: array<Float>;
  private let m_recentNext: Int32;
  // (probe) Host: our NPCs whose shooting action runs at a puppet with no
  // shot fired yet (since, last seen), and those said (a ring). Slots
  // (HoldSlots()), written by the shooting action and AIWeapon.Fire.
  private let m_holdBy: array<EntityID>;
  private let m_holdSince: array<Float>;
  private let m_holdSeen: array<Float>;
  private let m_holdSaid: array<EntityID>;
  private let m_holdSaidNext: Int32;
  // Guest: proxies whose own brain fired a shot, to put off again on the
  // tick (never from inside their behaviour's update). Slots (AwakeSlots()).
  private let m_awake: array<EntityID>;
  // Guest: the proxies' own shots dropped at AIWeapon.Fire, and their own
  // ranged hits that still reached our V (job threads: scalars, a count
  // lost to a race is harmless). Whether the `shot rounds` state is
  // registered (SayRounds, the tick).
  private let m_ownShots: Int32;
  private let m_ownHits: Int32;
  private let m_unseen: Bool;
  // A boss's grab of a remote V (Grabs.reds): its slots too exist before
  // this object is published.
  private let m_grabs: ref<TandemGrabs>;

  public static func AnnouncedSlots() -> Int32 {
    return 128;
  }

  public static func RecentSlots() -> Int32 {
    return 16;
  }

  public static func HoldSlots() -> Int32 {
    return 32;
  }

  public static func AwakeSlots() -> Int32 {
    return 16;
  }

  public static func LoggedSlots() -> Int32 {
    return 64;
  }

  // Before TandemTime publishes this object (Shots()): the slots exist
  // before any job thread can reach them.
  public func Start(game: GameInstance) -> Void {
    this.m_game = game;
    ArrayResize(this.m_announcedBy, TandemShots.AnnouncedSlots());
    ArrayResize(this.m_announcedAt, TandemShots.AnnouncedSlots());
    ArrayResize(this.m_announcedTime, TandemShots.AnnouncedSlots());
    ArrayResize(this.m_announcedGuided, TandemShots.AnnouncedSlots());
    ArrayResize(this.m_recentBy, TandemShots.RecentSlots());
    ArrayResize(this.m_recentAt, TandemShots.RecentSlots());
    ArrayResize(this.m_recentGuided, TandemShots.RecentSlots());
    ArrayResize(this.m_holdBy, TandemShots.HoldSlots());
    ArrayResize(this.m_holdSince, TandemShots.HoldSlots());
    ArrayResize(this.m_holdSeen, TandemShots.HoldSlots());
    ArrayResize(this.m_holdSaid, TandemShots.HoldSlots());
    ArrayResize(this.m_awake, TandemShots.AwakeSlots());
    ArrayResize(this.m_logged, TandemShots.LoggedSlots());
    this.EmptySlots();
    this.EmptyLogged();
    let grabs = new TandemGrabs();
    grabs.Start(game);
    this.m_grabs = grabs;
  }

  public func Grabs() -> ref<TandemGrabs> {
    return this.m_grabs;
  }

  // Every slot empty, sizes kept (the tick, a session's end, a test reset).
  private func EmptySlots() -> Void {
    let none = EntityID.FromHash(0ul);
    let i = 0;
    while i < ArraySize(this.m_announcedBy) {
      this.m_announcedBy[i] = none;
      this.m_announcedAt[i] = 0u;
      this.m_announcedTime[i] = 0.0;
      this.m_announcedGuided[i] = -1.0;
      i += 1;
    }
    i = 0;
    while i < ArraySize(this.m_recentBy) {
      this.m_recentBy[i] = none;
      this.m_recentAt[i] = 0.0;
      this.m_recentGuided[i] = -1.0;
      i += 1;
    }
    i = 0;
    while i < ArraySize(this.m_holdBy) {
      this.m_holdBy[i] = none;
      this.m_holdSince[i] = 0.0;
      this.m_holdSeen[i] = 0.0;
      this.m_holdSaid[i] = none;
      i += 1;
    }
    i = 0;
    while i < ArraySize(this.m_awake) {
      this.m_awake[i] = none;
      i += 1;
    }
  }

  public static func Of(game: GameInstance) -> ref<TandemShots> {
    let time = TandemTime.Of(game);
    return IsDefined(time) ? time.Shots() : null;
  }

  private func Now() -> Float {
    return EngineTime.ToFloat(GameInstance.GetEngineTime(this.m_game));
  }

  private func System() -> ref<TandemSystem> {
    return GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"TandemSystem") as TandemSystem;
  }

  // test reset: each once-only line may be said again (a scenario reads
  // it, the session keeps the list).
  public func ResayForTests() -> Void {
    this.EmptyLogged();
    let none = EntityID.FromHash(0ul);
    let i = 0;
    while i < ArraySize(this.m_holdSaid) {
      this.m_holdSaid[i] = none;
      i += 1;
    }
  }

  private func EmptyLogged() -> Void {
    let i = 0;
    while i < ArraySize(this.m_logged) {
      this.m_logged[i] = n"None";
      i += 1;
    }
  }

  // Said once per key (and session): slots too, as AIWeapon.Fire's paths say
  // their firsts from job threads; past LoggedSlots() keys, the oldest is
  // said again.
  // job thread safe: it writes one element of fixed slots never resized, and the ring's next index (a scalar)
  private func Once(key: CName, text: String) -> Void {
    if ArrayContains(this.m_logged, key) {
      return;
    }
    let size = ArraySize(this.m_logged);
    if size > 0 {
      let k = this.m_loggedNext;
      if k < 0 || k >= size {
        k = 0;
      }
      this.m_loggedNext = (k + 1) % size;
      this.m_logged[k] = key;
    }
    TandemNative.Log(text);
  }

  // Every frame of the session (TandemTime.Update).
  public func Tick() -> Void {
    let now = this.Now();
    // The NPCs we run fire at other Vs (their announcements expire by
    // their time, Announced); the proxies we show fire at ours.
    this.ShowReports();
    this.HandAttacks();
    this.FireIncoming(now);
    this.FinishCatchUps(now);
    this.PutOffAwake();
    this.SayRounds();
  }

  // ---- host ----

  // AIWeapon.Fire is about to run on the host (NpcAnims.reds' wrap): at a
  // guest's puppet, the shot goes to that guest's game instead of deciding
  // the hit here. The host still fires it, for its own view (the flash, the
  // sound, the NPC's ammo and timing): its hit on the puppet is dropped.
  // `tracked`: the AI fires a guided round (AIWeapon.Fire's
  // shouldTrackTarget: a smart weapon locked on the puppet, a missile rain):
  // the guest's proxy fires it guided at its V too.
  public func Announce(owner: wref<GameObject>, weapon: wref<WeaponObject>, target: ref<GameObject>, tbh: Float, trigger: gamedataTriggerMode, attack: TweakDBID, tracked: Bool) -> Void {
    if !IsDefined(owner) || !IsDefined(weapon) || !IsDefined(target) || !TandemOwn.Entity(this.m_game, owner.GetEntityID()) {
      return;
    }
    let system = this.System();
    if !IsDefined(system) {
      return;
    }
    let guest = system.PlayerOfPuppet(target.GetEntityID());
    let npc = system.SharedNpcOf(owner.GetEntityID());
    // An NPC the guests have no proxy of: the host decides, as before.
    if guest == 0u || npc == 0u {
      if guest != 0u || system.PlayerOfPuppet(owner.GetEntityID()) == 0u && TandemThreats.IsPuppet(target) {
        this.Once(n"notAnnounced", s"shots: a shot of ours at a puppet not announced (its player \(guest), the shooter's session id \(npc)): our game decides it (said once)");
      }
      return;
    }
    let time = TandemTime.Of(this.m_game);
    let factor = IsDefined(time) ? time.AppliedFactor(owner.GetEntityID()) : -1.0;
    if factor < 0.0 {
      factor = 1.0;
    }
    // Whether it may land: the game's own time between hits, here on the
    // puppet, from the NPC's real line of sight (the guest's proxy has no
    // senses: there it reads 0, and every shot missed). 0 lets it land on
    // the guest's game, any other value has it aimed to miss there.
    // By a player's rules, as it would be at our own V: a puppet is no
    // player to the game's own (TandemShouldHitAsPlayer, below).
    let decided = MaxF(tbh, 1.0);
    let component = target.GetTargetShootComponent();
    let host = GetPlayer(this.m_game);
    if IsDefined(component) && IsDefined(host) {
      let group = 1.0;
      let cover = 1.0;
      let why = 0;
      if component.TandemShouldHitAsPlayer(owner, weapon, tbh, host, guest, group, cover, why) {
        decided = 0.0;
      } else {
        if why >= 1 && why <= 3 {
          // (probe) boss-chimera: every shot at the partner aimed to miss
          // ("0 let land", b32), the puppet read not visible: which gate.
          let gate = why == 1 ? "a tech weapon's wall" : why == 2 ? "no line of sight to it (its visibility coefficient 0)" : "its accuracy or the distance coefficient 0";
          this.Once(n"missGate", s"shots: npc \(npc)'s shots at player \(guest) aimed to miss by \(gate) (said once)");
        }
        TandemShots.MissLine(npc, guest, owner, target, component, tbh, why);
      }
      this.Once(n"asPlayer", s"shots: shots at guests land by a V's time between hits (base \(TandemShots.Base(host)) for the puppet's \(TandemShots.Base(target)), with the group and cover coefficients)");
      if group != 1.0 || cover != 1.0 {
        this.Once(n"asPlayerFactors", s"shots: a shot at player \(guest): group x\(group), cover x\(cover) (a puppet had neither)");
      }
    } else {
      this.Once(n"noTbh", s"shots: player \(guest)'s puppet has no target shoot component: its game aims every shot to miss");
    }
    // proto::kShotAt*: 1 a smart weapon (its record's evolution), 2 guided.
    let flags = 0;
    if Equals(RPGManager.GetWeaponEvolution(weapon.GetItemID()), gamedataWeaponEvolution.Smart) {
      flags += 1;
    }
    if tracked {
      flags += 2;
      this.Once(n"announceGuided", s"shots: npc \(npc)'s smart rounds at player \(guest) are guided on their game (the host's AI tracks the target)");
    }
    TandemNative.SendShotAt(guest, npc, attack, ItemID.GetTDBID(weapon.GetItemID()), decided, EnumInt(trigger), factor, flags);
    this.NoteAnnounced(owner.GetEntityID(), guest, this.Now(), tracked);
    this.Once(n"announce", s"shots: npc \(npc)'s shots at player \(guest) are fired and decided on their game (first at speed \(factor))");
  }

  // A shot of that NPC of ours was announced to that guest: its slot's times,
  // else the ring's next slot.
  // script logic: a slot table's bookkeeping, no rule of play
  // job thread safe: it writes one element of fixed slots never resized, and the ring's next index (a scalar)
  public func NoteAnnounced(id: EntityID, guest: Uint32, now: Float, guided: Bool) -> Void {
    let size = ArraySize(this.m_announcedBy);
    if size == 0 {
      return;
    }
    let k = 0;
    while k < size && (this.m_announcedBy[k] != id || this.m_announcedAt[k] != guest) {
      k += 1;
    }
    if k == size {
      k = this.m_announcedNext;
      if k < 0 || k >= size {
        k = 0;
      }
      this.m_announcedNext = (k + 1) % size;
      this.m_announcedGuided[k] = -1.0;
    }
    this.m_announcedTime[k] = now;
    if guided {
      this.m_announcedGuided[k] = now;
    }
    this.m_announcedAt[k] = guest;
    this.m_announcedBy[k] = id;
  }

  // (probe) npcs-shoot-puppet 2026-12-21: for 30 s every shot of a ganger
  // at the puppet was aimed to miss, seen (detection 100, visible), its
  // combat target, the gate said once. Each shot aimed to miss, at debug:
  // which gate held and what the gates read (the AI's continuous line of
  // sight, the secondary point, the senses, the attitudes both ways, the
  // time since the last hit that landed).
  // script logic: a probe's log line, it decides nothing.
  // job thread safe: it reads and logs only
  public static func MissLine(npc: Uint32, guest: Uint32, owner: wref<GameObject>, target: ref<GameObject>, component: ref<TargetShootComponent>, tbh: Float, why: Int32) -> Void {
    let read = false;
    let sight = 0.0;
    let visible = false;
    let shooter: ref<GameObject> = owner;
    let gated = TandemShots.SightOf(shooter, target, guest, read, sight, visible);
    let source = owner.GetSourceShootComponent();
    let secondary = IsDefined(source) && source.CanSeeSecondaryPointOfTarget(target);
    let gate = why == 1 ? "a tech weapon's wall" : why == 2 ? "no line of sight" : why == 3 ? "accuracy or distance 0" : "the time between hits";
    let now = EngineTime.ToFloat(GameInstance.GetSimTime(target.GetGame()));
    TandemNative.LogDebug(s"shots: npc \(npc)'s shot at player \(guest) aimed to miss by \(gate): continuous line of sight \(sight) s (read \(read), times \(tbh)), the gate's \(gated) s, secondary point seen \(secondary), its senses see it \(visible); its attitude to the puppet \(EnumInt(GameObject.GetAttitudeTowards(owner, target))), the puppet's to it \(EnumInt(GameObject.GetAttitudeTowards(target, owner))); last hit \(now - component.m_tandemLastHit) s ago");
  }

  // Which of the others' puppets its senses see now, into `sees`; true when
  // one of them, or one it still follows from an earlier look.
  private static func Sees(npc: ref<ScriptedPuppet>, senses: ref<SenseComponent>, watched: array<ref<GameObject>>, you: Uint32, out sees: array<Bool>) -> Bool {
    let any = false;
    let i = 0;
    for v in watched {
      let visible = Cast<Uint32>(i + 1) != you && IsDefined(v) && senses.IsAgentVisible(v);
      ArrayPush(sees, visible);
      any = any || visible || npc.tandemSeenSince[i] >= 0.0;
      i += 1;
    }
    return any;
  }

  // Each round we share an NPC (Npcs.reds ShareListed, the game thread):
  // whether it sees each remote V's puppet now, kept for its shots
  // (combat::PuppetSeenSince, SightOf; research §13.440).
  public static func Look(npc: ref<ScriptedPuppet>, watched: array<ref<GameObject>>, you: Uint32) -> Void {
    let senses = npc.GetSensesComponent();
    if !IsDefined(senses) || npc.IsDead() {
      return;
    }
    let size = ArraySize(watched);
    if ArraySize(npc.tandemSeenSince) != size || ArraySize(npc.tandemSeenLast) != size {
      ArrayResize(npc.tandemSeenSince, size);
      ArrayResize(npc.tandemSeenLast, size);
      let k = 0;
      while k < size {
        npc.tandemSeenSince[k] = -1.0;
        npc.tandemSeenLast[k] = 0.0;
        k += 1;
      }
    }
    // It sees none of them and saw none lately (since: -1): nothing to
    // follow, nor its stat to read. Nearly every NPC of a street, ten times
    // a second.
    let sees: array<Bool>;
    let any = TandemShots.Sees(npc, senses, watched, you, sees);
    if !any {
      return;
    }
    let game = npc.GetGame();
    let now = EngineTime.ToFloat(GameInstance.GetSimTime(game));
    let cooldown = GameInstance.GetStatsSystem(game).GetStatValue(Cast<StatsObjectID>(npc.GetEntityID()), gamedataStatType.TBHsVisibilityCooldown);
    let i = 0;
    for seen in sees {
      npc.tandemSeenSince[i] = TandemCombatRules.PuppetSeenSince(seen, npc.tandemSeenSince[i], npc.tandemSeenLast[i], now, cooldown);
      if seen {
        npc.tandemSeenLast[i] = now;
      }
      i += 1;
    }
  }

  // The continuous line of sight our NPC's shot at a remote V's puppet
  // reads (combat::PuppetLineOfSight, research §13.440): the engine's, or
  // the NPC's own sight of it (Look) where the engine keeps none for a
  // puppet. Out: what the engine read, and whether the NPC sees it now.
  // job thread safe: it only reads (Look writes the NPC's slots on the tick)
  public static func SightOf(owner: ref<GameObject>, target: ref<GameObject>, guest: Uint32, out read: Bool, out engine: Float, out seen: Bool) -> Float {
    engine = 0.0;
    let source = owner.GetSourceShootComponent();
    read = IsDefined(source) && source.GetContinuousLineOfSightToTarget(target, engine);
    let npc = owner as ScriptedPuppet;
    let senses: ref<SenseComponent>;
    if IsDefined(npc) {
      senses = npc.GetSensesComponent();
    }
    seen = IsDefined(senses) && senses.IsAgentVisible(target);
    let since = -1.0;
    let last = 0.0;
    let k = Cast<Int32>(guest) - 1;
    if IsDefined(npc) && k >= 0 && k < ArraySize(npc.tandemSeenSince) && k < ArraySize(npc.tandemSeenLast) {
      since = npc.tandemSeenSince[k];
      last = npc.tandemSeenLast[k];
    }
    let game = owner.GetGame();
    let id = Cast<StatsObjectID>(owner.GetEntityID());
    let stats = GameInstance.GetStatsSystem(game);
    return TandemCombatRules.PuppetLineOfSight(read, engine, seen, since, last, EngineTime.ToFloat(GameInstance.GetSimTime(game)), stats.GetStatValue(id, gamedataStatType.TBHsVisibilityCooldown), stats.GetStatValue(id, gamedataStatType.TBHsMinimumLineOfSightTime), stats.GetStatValue(id, gamedataStatType.TBHsSensesTraceLoSIncreaseSpeed));
  }

  // The attacks of NPCs we run at a puppet that only its V's game lands
  // (Threats.reds queues them from the AI's job thread): a boss's grab,
  // whose sweep finds the Player collision layer alone (research §13.234):
  // decided by our sweep on the puppet's capsule, or handed at once
  // (Grabs.reds). Handed to that V's game as a shot is (NpcShotAt,
  // kShotAtMelee 4), whose proxy makes it at its V with the AI's own sub
  // action (Grab, below): the hit, its effects and V's half of the paired
  // finisher are that game's, as vanilla's at its player.
  private func HandAttacks() -> Void {
    let system = this.System();
    if IsDefined(system) && IsDefined(this.m_grabs) {
      this.m_grabs.Tick(system, this.Now());
    }
  }

  // Whom one of our NPC's shots is at: the target AIWeapon.Fire names, else
  // its combat target when the point it fires at is at that target (core's
  // combat::AimOf). An AI action aimed at a position fires with no target
  // (AISubActionShootWithWeapon, final.reds 417686: Placide's shotgun, the
  // Defender droid's burst): unannounced, its pellets flew at the puppet's
  // feet here and the proxy's cosmetic copy hit the guest's V, dropped as a
  // proxy's own (boss-placide, boss-pl-droid, 2026-12-01). None: nobody.
  public func AimOf(owner: wref<GameObject>, target: ref<GameObject>, point: Vector4) -> ref<GameObject> {
    let npc = owner as ScriptedPuppet;
    let ai = IsDefined(npc) && !IsDefined(target) ? npc.GetAIControllerComponent() : null;
    let combat: wref<GameObject> = null;
    if IsDefined(ai) {
      combat = FromVariant<wref<GameObject>>(ai.GetBehaviorArgument(n"CombatTarget"));
    }
    let distance = -1.0;
    if IsDefined(combat) {
      let at = combat.GetWorldPosition();
      distance = Vector4.Distance(point, at);
    }
    let aim = TandemCombatRules.ShotAim(IsDefined(target), IsDefined(combat), !Vector4.IsZero(point), distance);
    if aim == 1 {
      if IsDefined(npc) && !TandemThreats.IsPuppet(target) {
        this.SayNamedOther(npc, target, point);
      }
      return target;
    }
    if aim == 2 {
      let system = this.System();
      let player = IsDefined(system) ? system.PlayerOfPuppet(combat.GetEntityID()) : 0u;
      if player != 0u {
        this.Once(n"aimedAtPoint", s"shots: a shot of ours fired at a point (no target named) is at its combat target, player \(player)'s puppet, \(distance) m from it (said once)");
      }
      return combat;
    }
    if IsDefined(npc) {
      this.SayAtNobody(combat, point, distance);
    }
    return null;
  }

  // (probe) Placide's and the Defender droid's shots were announced neither
  // way and nothing said why (boss-placide, b30): a shot at a point that is
  // at nobody, once per session and reason.
  private func SayAtNobody(combat: wref<GameObject>, point: Vector4, distance: Float) -> Void {
    let player = IsDefined(combat) && IsDefined(this.System()) ? this.System().PlayerOfPuppet(combat.GetEntityID()) : 0u;
    let reason = !IsDefined(combat) ? n"aimNoCombat" : Vector4.IsZero(point) ? n"aimNoPoint" : n"aimFar";
    let whom = !IsDefined(combat) ? "none" : player != 0u ? s"player \(player)'s puppet" : EntityID.ToDebugStringDecimal(combat.GetEntityID());
    this.Once(reason, s"shots: a shot of ours at a point is at nobody (said once): combat target \(whom), point \(Vector4.IsZero(point) ? "none" : s"\(distance) m from it")");
  }

  // (probe) Placide's and the Defender droid's shots fired (the partner's
  // proxy drew them) but neither announced nor at nobody (no line at all,
  // b32): AIWeapon.Fire named a target that is no puppet while the NPC's
  // combat target is one. Which object, once per session: our V (an AI
  // action target of type Player, the local V), or another.
  private func SayNamedOther(npc: ref<ScriptedPuppet>, target: ref<GameObject>, point: Vector4) -> Void {
    let ai = npc.GetAIControllerComponent();
    let combat: wref<GameObject> = null;
    if IsDefined(ai) {
      combat = FromVariant<wref<GameObject>>(ai.GetBehaviorArgument(n"CombatTarget"));
    }
    if !IsDefined(combat) || !TandemThreats.IsPuppet(combat) {
      return;
    }
    let system = this.System();
    let player = IsDefined(system) ? system.PlayerOfPuppet(combat.GetEntityID()) : 0u;
    let host = GetPlayer(this.m_game);
    let ours = IsDefined(host) && target.GetEntityID() == host.GetEntityID();
    let whom = ours ? "our V" : s"\(NameToString(target.GetClassName())) \(EntityID.ToDebugStringDecimal(target.GetEntityID()))";
    let at = combat.GetWorldPosition();
    let from = Vector4.IsZero(point) ? "no point" : s"its point \(Vector4.Distance(point, at)) m from the puppet";
    this.Once(ours ? n"namedOurV" : n"namedOther", s"shots: a shot of ours names \(whom), \(Vector4.Distance(target.GetWorldPosition(), at)) m from player \(player)'s puppet, its combat target (\(from)): not announced (said once)");
  }

  // (probe) Host: AISubActionShootWithWeapon.Update ran for an NPC (the
  // wrap below). Placide and the Defender droid held their upper body in
  // Shoot at the partner's puppet for 40 s and never reached AIWeapon.Fire
  // (no `shots:` line, NpcShot nor NpcShotAt sent, b33, §13.207): after 3 s
  // of one such action with no shot, which of its own early returns holds,
  // once per NPC. A job thread, several NPCs at once: slots only (above).
  // script logic: (probe) bookkeeping of a log line, no rule of play
  public func Shooting(context: ScriptExecutionContext, record: wref<AISubActionShootWithWeapon_Record>, duration: Float) -> Void {
    let npc = ScriptExecutionContext.GetOwner(context) as ScriptedPuppet;
    if !IsDefined(npc) || !IsDefined(record) {
      return;
    }
    let id = npc.GetEntityID();
    if ArrayContains(this.m_holdSaid, id) {
      return;
    }
    let now = this.Now();
    let i = ArrayFindFirst(this.m_holdBy, id);
    if i < 0 {
      let ai = npc.GetAIControllerComponent();
      let combat: wref<GameObject> = null;
      if IsDefined(ai) {
        combat = FromVariant<wref<GameObject>>(ai.GetBehaviorArgument(n"CombatTarget"));
      }
      if TandemThreats.IsPuppet(combat) && TandemOwn.Entity(this.m_game, id) {
        // A free slot, else the first one's NPC is forgotten.
        let none = EntityID.FromHash(0ul);
        let free = ArrayFindFirst(this.m_holdBy, none);
        if free < 0 {
          free = 0;
        }
        if free < ArraySize(this.m_holdBy) {
          this.m_holdSince[free] = now;
          this.m_holdSeen[free] = now;
          this.m_holdBy[free] = id;
        }
      }
      return;
    }
    // Not seen for a second: another shooting action, counted afresh.
    if now - this.m_holdSeen[i] > 1.0 || now < this.m_holdSeen[i] {
      this.m_holdSince[i] = now;
    }
    this.m_holdSeen[i] = now;
    if now - this.m_holdSince[i] < 3.0 {
      return;
    }
    let size = ArraySize(this.m_holdSaid);
    if size > 0 {
      let k = this.m_holdSaidNext;
      if k < 0 || k >= size {
        k = 0;
      }
      this.m_holdSaidNext = (k + 1) % size;
      this.m_holdSaid[k] = id;
    }
    let system = this.System();
    let npcId = IsDefined(system) ? system.SharedNpcOf(id) : 0u;
    TandemNative.Log(s"shots: npc \(npcId) (\(TandemNames.Of(npc.GetRecordID()))) shoots at a puppet for \(now - this.m_holdSince[i]) s with no shot fired: \(this.HoldOf(context, record, duration)) (said once)");
  }

  // One of our NPCs fired (AIWeapon.Fire, a job thread): not held, its slot
  // emptied.
  public func Fired(id: EntityID) -> Void {
    let i = ArrayFindFirst(this.m_holdBy, id);
    if i >= 0 {
      this.m_holdBy[i] = EntityID.FromHash(0ul);
    }
  }

  // script logic: (probe) vanilla's own early returns of
  // AISubActionShootWithWeapon.Update (final.reds:417618-417686), in its
  // order, read to name the one that holds
  private func HoldOf(context: ScriptExecutionContext, record: wref<AISubActionShootWithWeapon_Record>, duration: Float) -> String {
    let owner = ScriptExecutionContext.GetOwner(context);
    let weapon: wref<WeaponObject>;
    let slot = 0;
    while slot < record.GetWeaponSlotsCount() && !IsDefined(weapon) {
      weapon = GameInstance.GetTransactionSystem(this.m_game).GetItemInSlot(owner, record.GetWeaponSlotsItem(slot).GetID()) as WeaponObject;
      slot += 1;
    }
    if !IsDefined(weapon) {
      return s"no weapon in its action's \(record.GetWeaponSlotsCount()) slot(s)";
    }
    if record.Delay() > 0.0 && duration < record.Delay() {
      return s"its action's delay (\(record.Delay()) s, at \(duration) s)";
    }
    let count = record.GetPauseConditionCount();
    let c = 0;
    while c < count {
      let condition = record.GetPauseConditionItem(c);
      if IsDefined(condition) && AICondition.CheckActionCondition(context, condition) {
        return s"its pause condition \(TandemNames.Of(condition.GetID())) (\(c + 1) of \(count)) holds; of vanilla's shooting pause, \(this.PauseParts(context))";
      }
      c += 1;
    }
    let held = TandemNames.Of(ItemID.GetTDBID(weapon.GetItemID()));
    if !weapon.IsAttached() {
      return s"its \(held) not attached";
    }
    if AIWeapon.HasExceededDesiredNumberOfShots(weapon) {
      return s"its \(held)'s shots for this action done";
    }
    let next = AIWeapon.GetNextShotTimeStamp(weapon);
    if duration < next {
      return s"its \(held)'s next shot due at \(next) s, the action at \(duration) s";
    }
    if Equals(AIActionHelper.GetLastRequestedTriggerMode(weapon), gamedataTriggerMode.Charge) {
      return s"its \(held) charging";
    }
    // None: then whom the action's target record names (AIWeapon.Fire's).
    let target: wref<GameObject>;
    let at = Vector4(0.0, 0.0, 0.0, 0.0);
    AIActionTarget.Get(context, record.Target(), false, target, at);
    let whom = !IsDefined(target) ? "nobody" : TandemThreats.IsPuppet(target) ? "a puppet" : target.IsPlayer() ? "our V" : NameToString(target.GetClassName());
    return s"none of its early returns (its \(held), its action's target \(whom), point \(Vector4.IsZero(at) ? "none" : s"\(Vector4.Distance(at, owner.GetWorldPosition())) m from it"))";
  }

  // (probe) The parts of vanilla's shooting pause that hold, each wrapped
  // as an action condition (tweaks/tandem/shots.tweak): the droid's pause
  // (ShootActions.SubActionShootWithWeaponFromHip_inline0) held at a puppet
  // after #428 marked puppets as players (b34, §13.207).
  private func PauseParts(context: ScriptExecutionContext) -> String {
    let parts: array<TweakDBID>;
    ArrayPush(parts, t"Tandem.ShootPause_OnScreenArmNotAimed");
    ArrayPush(parts, t"Tandem.ShootPause_FriendlyFire");
    ArrayPush(parts, t"Tandem.ShootPause_DontShootTarget");
    ArrayPush(parts, t"Tandem.ShootPause_AimCommand");
    ArrayPush(parts, t"Tandem.ShootPause_NoHipView");
    ArrayPush(parts, t"Tandem.ShootPause_NoChestView");
    ArrayPush(parts, t"Tandem.ShootPause_ChestViewWithin3m");
    ArrayPush(parts, t"Tandem.ShootPause_HipViewWithin1dot5m");
    ArrayPush(parts, t"Tandem.ShootPause_TargetPlayerOrPuppet");
    ArrayPush(parts, t"Tandem.ShootPause_TargetMarkedPuppet");
    let held = "";
    let read = 0;
    for id in parts {
      let record = TweakDBInterface.GetAIActionConditionRecord(id);
      if IsDefined(record) {
        read += 1;
        if AICondition.CheckActionCondition(context, record) {
          held += s" \(TandemNames.Of(id))";
        }
      }
    }
    // What those parts read (AICondition.Check of AITargetCond_Record and
    // AILookAtCond_Record, final.reds:114475, :113750): a humanoid's view
    // from its chest and hip is to its senses' main tracked object, any
    // other's to the target; the right arm's aim (2: on).
    let npc = ScriptExecutionContext.GetOwner(context) as ScriptedPuppet;
    let ai = IsDefined(npc) ? npc.GetAIControllerComponent() : null;
    let combat: wref<GameObject> = null;
    if IsDefined(ai) {
      combat = FromVariant<wref<GameObject>>(ai.GetBehaviorArgument(n"CombatTarget"));
    }
    let senses = IsDefined(npc) ? npc.GetSensesComponent() : null;
    let board = IsDefined(ai) ? ai.GetShootingBlackboard() : null;
    let readings = "";
    if IsDefined(npc) && IsDefined(senses) && IsDefined(combat) {
      readings = s"; humanoid \(npc.IsHumanoid()), view ends from the chest \(npc.GetDistToTraceEndFromPosToMainTrackedObject(AdditionalTraceType.Chest)) m, from the hip \(npc.GetDistToTraceEndFromPosToMainTrackedObject(AdditionalTraceType.Hip)) m, to the target \(senses.GetVisibilityTraceEndToAgentDist(combat)) m, right arm's aim \(IsDefined(board) ? board.GetInt(GetAllBlackboardDefs().AIShooting.rightArmLookAtLimitReached) : -1)\(this.AimReadings(context, npc, combat))";
    }
    return s"\(read) part(s) read, true:\(StrLen(held) > 0 ? held : " none")\(readings)";
  }

  // (probe) What the right arm's look-at aims at (the shoot actions' RightHand
  // look-at: the combat target's Chest slot by its shared belief position,
  // the slot itself while the tracker sees it, AIActionLookat.Activate):
  // whether the tracker sees the puppet, how far its belief and shared
  // belief are from the puppet's Chest slot, and how far the NPC faces from
  // it. Placide and the droid held with the arm's look-at in transition (1)
  // while on the host's screen (b35, §13.218).
  private func AimReadings(context: ScriptExecutionContext, npc: ref<ScriptedPuppet>, combat: ref<GameObject>) -> String {
    let chest = combat.GetWorldPosition();
    let body = combat as ScriptedPuppet;
    let slots = IsDefined(body) ? body.GetSlotComponent() : null;
    let transform: WorldTransform; // assigned on every path: read only when GetSlotTransform filled it
    if IsDefined(slots) && slots.GetSlotTransform(n"Chest", transform) {
      chest = WorldPosition.ToVector4(WorldTransform.GetWorldPosition(transform));
    }
    let toward = chest - npc.GetWorldPosition();
    let forward = npc.GetWorldForward();
    let facing = Vector4.GetAngleDegAroundAxis(toward, forward, Vector4(0.0, 0.0, 1.0, 0.0));
    let threat: TrackedLocation; // assigned on every path: read only after ThreatFromEntity fills it
    if !TargetTrackingExtension.GetTrackedLocation(context, combat, threat) {
      return s", facing \(facing) degrees off its Chest slot, not a threat of its tracker";
    }
    let belief = threat.location.position;
    let shared = threat.sharedLocation.position;
    return s", facing \(facing) degrees off its Chest slot; its tracker sees it \(threat.visible), belief \(Vector4.Distance(belief, chest)) m from the slot (accuracy \(threat.accuracy)), shared \(Vector4.Distance(shared, chest)) m (accuracy \(threat.sharedAccuracy))";
  }

  // ---- (guest) a proxy's own brain ----

  // AIWeapon.Fire with a proxy as the shooter (NpcAnims.reds' wrap). The
  // proxy fires the host's shots at our V through AI_ShootAt (Fire below),
  // never through AIWeapon.Fire: this is the proxy's own behaviour, and
  // dropped, brain on or off. Placide's and the Defender droid's proxies
  // fired at our V by the hundred while the host's NPC fired none (b33,
  // §13.207); with its brain off Placide's still did, and its own hits within
  // 3 s of a shot handed to us hurt our V as that shot's (§13.230): a hit
  // names no shot, so its shot is where it is stopped. Its brain on: put
  // off again on the tick. True: dropped.
  // job thread safe: it writes a counter (a scalar), one fixed slot and Once's fixed slots
  public func ProxyFires(owner: wref<GameObject>, target: ref<GameObject>) -> Bool {
    this.m_ownShots += 1;
    let npc = owner as ScriptedPuppet;
    if !IsDefined(npc) {
      return true;
    }
    let system = this.System();
    let proxy = IsDefined(system) ? system.NpcOfProxy(npc.GetEntityID()) : 0u;
    let whom = !IsDefined(target) ? "a point" : target == GetPlayer(this.m_game) ? "our V" : NameToString(target.GetClassName());
    if !TandemProxies.Awake(npc) {
      this.Once(n"proxyFiresAsleep", s"shots: proxy \(proxy) fires at \(whom) through AIWeapon.Fire with its brain off: its shot dropped (said once)");
      return true;
    }
    // A free slot; none: a later shot of it takes one, its brain on until.
    let id = npc.GetEntityID();
    if !ArrayContains(this.m_awake, id) {
      let none = EntityID.FromHash(0ul);
      let free = ArrayFindFirst(this.m_awake, none);
      if free >= 0 {
        this.m_awake[free] = id;
      }
    }
    this.Once(n"proxyFiresAwake", s"shots: proxy \(proxy)'s own brain is on and fires at \(whom): its shot dropped, its brain put off again (said once)");
    return true;
  }

  // The proxies whose own brain fired: off again, on the tick, each slot
  // emptied before (a shot meanwhile takes it again).
  private func PutOffAwake() -> Void {
    let none = EntityID.FromHash(0ul);
    let i = 0;
    while i < ArraySize(this.m_awake) {
      let id = this.m_awake[i];
      if EntityID.IsDefined(id) {
        this.m_awake[i] = none;
        let npc = GameInstance.FindEntityByID(this.m_game, id) as ScriptedPuppet;
        if IsDefined(npc) && TandemOwn.IsProxy(this.m_game, id) {
          TandemProxies.Pacify(npc);
        }
      }
      i += 1;
    }
  }

  // The time between hits' base coefficient of a target (TBHsBaseCoefficient).
  public static func Base(target: ref<GameObject>) -> Float {
    return GameInstance.GetStatsSystem(target.GetGame()).GetStatValue(Cast<StatsObjectID>(target.GetEntityID()), gamedataStatType.TBHsBaseCoefficient);
  }

  // A hit on a guest's puppet from a shot that guest's game simulates: not
  // decided here (ProcessPipeline, Combat.reds). Our own report-driven hit
  // reaction carries DealNoDamage and passes.
  public func SimulatedByGuest(hitEvent: ref<gameHitEvent>) -> Bool {
    if !IsDefined(hitEvent) || !IsDefined(hitEvent.target) || hitEvent.attackData.HasFlag(hitFlag.DealNoDamage) {
      return false;
    }
    if !AttackData.IsRangedOrDirect(hitEvent.attackData.GetAttackType()) {
      return false;
    }
    let from = hitEvent.attackData.GetInstigator();
    let system = this.System();
    if !IsDefined(from) || !IsDefined(system) {
      return false;
    }
    let guest = system.PlayerOfPuppet(hitEvent.target.GetEntityID());
    if guest == 0u {
      return false;
    }
    let id = from.GetEntityID();
    let blast = TandemShots.IsBlast(hitEvent);
    let now = this.Now();
    let i = 0;
    while i < ArraySize(this.m_announcedBy) {
      if this.m_announcedBy[i] == id && this.m_announcedAt[i] == guest && TandemShots.InFlight(now, this.m_announcedTime[i], this.m_announcedGuided[i], blast) {
        this.Once(n"dropped", s"shots: the host's own hit of a shot at player \(guest) is left to their game");
        return true;
      }
      i += 1;
    }
    return false;
  }

  // Whether the hit is of a shot our NPC fired at another V's puppet: that
  // player's game's to count (Announce), ours for its looks. The damage
  // pipeline: it only reads.
  public func HandedAway(hitEvent: ref<gameHitEvent>) -> Bool {
    let id = hitEvent.attackData.GetInstigator().GetEntityID();
    let blast = TandemShots.IsBlast(hitEvent);
    let now = this.Now();
    let i = 0;
    while i < ArraySize(this.m_announcedBy) {
      if this.m_announcedBy[i] == id && this.m_announcedAt[i] != 0u && TandemShots.InFlight(now, this.m_announcedTime[i], this.m_announcedGuided[i], blast) {
        return true;
      }
      i += 1;
    }
    return false;
  }

  // An announcement still stands: younger than any shot's flight (3 s at a
  // bubble's speed covers 150 m at 0.25 for the slowest NPC projectiles).
  private static func Announced(now: Float, at: Float) -> Bool {
    return now >= at && now - at <= 3.0;
  }

  // A hit is of a round fired at `at`, or (`blast`) of a guided one fired at
  // `guided` (-1: none). A guided one may be a boss's missile
  // (RainMissileProjectile): it climbs up to 4.25 s, then curves in at
  // 20 m/s, so it landed up to 3.8 s after Smasher fired it from 26 m; past
  // the 3 s both games gave the hit to the wrong one, and the V's game took
  // it for a proxy's own (research combat.md §13.230; boss-late-join
  // 2026-12-26).
  public static func InFlight(now: Float, at: Float, guided: Float, blast: Bool) -> Bool {
    return TandemShots.Announced(now, at) || blast && guided >= 0.0 && now >= guided && now - guided <= 10.0;
  }

  // A round's blast where it lands (ProjectileGameEffectHelper's explosion
  // effects), not a bullet's or a beam's hit.
  // job thread safe: it only reads
  private static func IsBlast(hitEvent: ref<gameHitEvent>) -> Bool {
    let definition = hitEvent.attackData.GetAttackDefinition();
    if !IsDefined(definition) {
      return false;
    }
    let record = definition.GetRecord() as Attack_GameEffect_Record;
    return IsDefined(record) && Equals(record.EffectName(), n"royce_explosions");
  }

  // The guests' reports: the game's own hit reaction on the puppet, from
  // the NPC that shot, dealing nothing (the damage was the guest's).
  private func ShowReports() -> Void {
    let system = this.System();
    if !IsDefined(system) {
      return;
    }
    for hit in TandemNative.TakeShotHits() {
      let body = system.PuppetOf(hit.player) as ScriptedPuppet;
      let npcs = system.NpcsSync();
      let shooter = IsDefined(npcs) ? GameInstance.FindEntityByID(this.m_game, npcs.EntityOfNpc(hit.npc)) as GameObject : null;
      if IsDefined(body) && IsDefined(shooter) && !body.IsDead() {
        TandemShots.ShowHit(body, shooter, hit.player, Vector4(hit.x, hit.y, hit.z, 1.0), Vector4(hit.dx, hit.dy, hit.dz, 0.0));
      }
      this.Once(n"report", s"shots: player \(hit.player) reports npc \(hit.npc)'s shot hit their V (shown on the puppet: \(IsDefined(body) && IsDefined(shooter)))");
    }
  }

  // A bullet's hit on the puppet as the game shows one (its hit reaction,
  // sounds, effects), dealing nothing: the hit a ShotHit names (a game tells
  // its V's hits as HitTaken now, HitsTaken.reds; the simulated V still
  // says ShotHit), queued as any hit a V took, on the zone at its height.
  public static func ShowHit(body: ref<ScriptedPuppet>, shooter: ref<GameObject>, player: Uint32, at: Vector4, way: Vector4) -> Void {
    let hits = TandemHitsTaken.Of(body.GetGame());
    if !IsDefined(hits) {
      return;
    }
    let feet = body.GetWorldPosition();
    let offset = Vector4(at.X - feet.X, at.Y - feet.Y, at.Z - feet.Z, 0.0);
    hits.Queue(body, shooter, TweakDBInterface.GetAttackRecord(t"Attacks.REMOVE_BulletWithDamage"), 10, at, way, TandemHitsTaken.ZoneAt(body, offset), 0, false);
    hits.NoteShown(player);
  }

  // ---- guest ----

  private func FireIncoming(now: Float) -> Void {
    for shot in TandemNative.TakeShotsAt() {
      ArrayPush(this.m_waiting, shot);
      ArrayPush(this.m_waitingSince, now);
    }
    let waiting = this.m_waiting;
    let since = this.m_waitingSince;
    ArrayClear(this.m_waiting);
    ArrayClear(this.m_waitingSince);
    let i = 0;
    while i < ArraySize(waiting) {
      if !this.Fire(waiting[i], now) {
        // Its proxy is spawning (bodies take a couple of seconds) or its
        // weapon is being put in its hand: up to 3 s.
        if now - since[i] < 3.0 {
          ArrayPush(this.m_waiting, waiting[i]);
          ArrayPush(this.m_waitingSince, since[i]);
        } else {
          TandemNative.Log(s"shots: npc \(waiting[i].npc)'s shot at us lost (waited 3 s: \(this.m_waitingFor))");
        }
      }
      i += 1;
    }
    // Weapons given a while ago: long in the proxy's hand, or it is gone.
    let g = 0;
    while g < ArraySize(this.m_givenAt) {
      if now - this.m_givenAt[g] > 10.0 || now < this.m_givenAt[g] {
        ArrayErase(this.m_givenTo, g);
        ArrayErase(this.m_givenAt, g);
      } else {
        g += 1;
      }
    }
    // Fired just now: their projectiles have been set up.
    while ArraySize(this.m_firedTime) > 0 && now - this.m_firedTime[0] > 0.5 {
      ArrayErase(this.m_firedBy, 0);
      ArrayErase(this.m_firedFactor, 0);
      ArrayErase(this.m_firedBoost, 0);
      ArrayErase(this.m_firedBoostSeconds, 0);
      ArrayErase(this.m_firedTime, 0);
    }
  }

  // The shot, from the proxy's weapon at our V, as AIWeapon.Fire aims one at
  // a player (final.reds:173195-173307): the head, 15 cm lower, the
  // target's miss offset, the weapon's AI spread. No ammo is spent on the
  // proxy (the host's NPC has the magazine). False: not ready yet.
  private func Fire(shot: TandemShotAt, now: Float) -> Bool {
    let system = this.System();
    let npcs = IsDefined(system) ? system.NpcsSync() : null;
    let player = GetPlayer(this.m_game);
    if !IsDefined(npcs) || !IsDefined(player) {
      this.m_waitingFor = "no session";
      return false;
    }
    let proxy = GameInstance.FindEntityByID(this.m_game, npcs.EntityOfNpc(shot.npc)) as ScriptedPuppet;
    if !IsDefined(proxy) {
      this.m_waitingFor = "no proxy";
      return false;
    }
    // Its NPC died since (its death came first, or the shot waited for the
    // proxy): a corpse fires nothing, and is handed no weapon to loot.
    if proxy.IsDead() {
      TandemNative.LogDebug(s"shots: npc \(shot.npc)'s shot dropped: its proxy is a corpse");
      return true;
    }
    if (shot.flags & 4) != 0 {
      return this.Grab(shot, proxy, player);
    }
    let slot = t"AttachmentSlots.WeaponRight";
    let weapon = GameInstance.GetTransactionSystem(this.m_game).GetItemInSlot(proxy, slot) as WeaponObject;
    // NPC anims (NpcAnims.reds) puts the host's weapon in the proxy's hand
    // from the NPC's own animation state: that one is used as it is (never
    // swapped here, the two would undo each other). Only an empty hand gets
    // the shot's weapon.
    // A shot named with an item that is no weapon (a crowd NPC's phone in
    // its hand: npcs-shoot-guest, 2026-11-22) would wait for an empty hand
    // for ever: a pistol stands in for it.
    let shotWeapon = shot.weapon;
    let item = TweakDBInterface.GetItemRecord(shotWeapon);
    let category: wref<ItemCategory_Record> = null;
    if IsDefined(item) {
      category = item.ItemCategory();
    }
    if TDBID.IsValid(shotWeapon) && (!IsDefined(category) || NotEquals(category.Type(), gamedataItemCategory.Weapon)) {
      shotWeapon = t"Items.Preset_Lexington_Default";
    }
    if !IsDefined(weapon) && TDBID.IsValid(shotWeapon) {
      if !this.m_handed {
        this.m_handed = true;
        TandemNative.LogDebug(s"shots: npc \(shot.npc)'s proxy has nothing in its hand: given \(TandemNames.Of(shotWeapon))\(shotWeapon != shot.weapon ? s" (for \(TandemNames.Of(shot.weapon)), no weapon)" : "")");
      }
      let given = ArrayFindFirst(this.m_givenTo, proxy.GetEntityID());
      if given < 0 || now - this.m_givenAt[given] > 2.0 || now < this.m_givenAt[given] {
        if given < 0 {
          ArrayPush(this.m_givenTo, proxy.GetEntityID());
          ArrayPush(this.m_givenAt, now);
        } else {
          this.m_givenAt[given] = now;
        }
        TandemWeapons.Hold(proxy, slot, shotWeapon);
      }
      this.m_waitingFor = "an empty hand";
      return false;
    }
    if !IsDefined(weapon) {
      this.m_waitingFor = "no weapon given";
      return false;
    }
    if !weapon.IsAttached() {
      this.m_waitingFor = s"its \(TandemNames.Of(ItemID.GetTDBID(weapon.GetItemID()))) not attached";
      return false;
    }
    // The host's NPC is shooting at us: so is its proxy here, whatever its
    // group says (a friendly attacker's hits are dropped, CheckForQuickExit).
    let agent = proxy.GetAttitudeAgent();
    if IsDefined(agent) && IsDefined(player.GetAttitudeAgent()) && NotEquals(agent.GetAttitudeTowards(player.GetAttitudeAgent()), EAIAttitude.AIA_Hostile) {
      agent.SetAttitudeTowards(player.GetAttitudeAgent(), EAIAttitude.AIA_Hostile);
    }
    // A smart gun's round the host's AI tracks (kShotAtTracked): aimed at
    // the best of our V's targeting components and guided onto it, as
    // AIWeapon.Fire fires one with shouldTrackTarget (final.reds:173200).
    let component: wref<TargetingComponent>;
    if (shot.flags & 2) != 0 {
      // A player's is its primary one, as AIWeapon.Fire takes it for a
      // target that is the player (final.reds, `target.IsPlayer()`); the
      // targeting system's best found none on our V (2026-11-21).
      component = player.GetPrimaryTargetingComponent();
      if !IsDefined(component) {
        component = GameInstance.GetTargetingSystem(this.m_game).GetBestComponentOnTargetObject(weapon.GetWorldPosition(), weapon.GetWorldForward(), player, TargetComponentFilterType.Shooting);
      }
      if !IsDefined(component) {
        this.Once(n"guidedNoComponent", s"shots: npc \(shot.npc)'s guided round has no targeting component of our V to home on: fired plain");
      }
    }
    let guided = IsDefined(component);
    let aim = Vector4(0.0, 0.0, 0.0, 0.0);
    let head = guided ? IPositionProvider.CreatePlacedComponentPositionProvider(component) : IPositionProvider.CreateSlotPositionProvider(player, n"Head");
    if !IsDefined(head) || !head.CalculatePosition(aim) {
      aim = player.GetWorldPosition();
      aim.Z += 1.6;
    }
    aim.Z -= 0.15;
    let stats = GameInstance.GetStatsSystem(this.m_game);
    let weaponStats = Cast<StatsObjectID>(weapon.GetEntityID());
    let maxSpread = stats.GetStatValue(weaponStats, gamedataStatType.SpreadMaxAI);
    let offset = Vector4(0.0, 0.0, 0.0, 0.0);
    let target = player.GetTargetShootComponent();
    let miss = false;
    if IsDefined(target) {
      offset = target.HandleBeingShot(proxy, weapon, aim, maxSpread, shot.tbh, miss);
    }
    if !miss {
      this.m_decidedHits += 1;
    }
    let params: gameprojectileWeaponParams;
    params.hitPlaneOffset = offset;
    params.shootingOffset = stats.GetStatValue(weaponStats, gamedataStatType.ShootingOffsetAI);
    // A native struct local is not cleared by the script VM: the smart
    // fields are set on both paths.
    params.smartGunSpreadOnHitPlane = Vector3(0.0, 0.0, 0.0);
    params.smartGunAccuracy = guided ? 1.0 : 0.0;
    params.smartGunIsProjectileGuided = guided;
    params.trackedTargetComponent = component;
    // A guided round the time between hits says must miss flies past our
    // V instead of homing into it (as AIWeapon.Fire has it).
    if guided && miss {
      gameprojectileWeaponParams.AddObjectToIgnoreCollisionWith(params, player.GetEntityID());
    }
    // Aimed at our V: the other Vs' puppets here do not catch it (on the
    // host's game the NPC's shot at us passed them by too).
    for other in system.PuppetPlayers() {
      let puppet = system.PuppetOf(other);
      if IsDefined(puppet) {
        gameprojectileWeaponParams.AddObjectToIgnoreCollisionWith(params, puppet.GetEntityID());
      }
    }
    let perShot = Cast<Int32>(stats.GetStatValue(weaponStats, gamedataStatType.ProjectilesPerShot));
    let at: WorldPosition; // assigned on every path: filled whole by WorldPosition.SetVector4 at once
    WorldPosition.SetVector4(at, aim + offset);
    ArrayPush(this.m_firedBy, proxy.GetEntityID());
    ArrayPush(this.m_firedFactor, shot.factor);
    ArrayPush(this.m_firedBoost, shot.boost);
    ArrayPush(this.m_firedBoostSeconds, shot.boostSeconds);
    ArrayPush(this.m_firedTime, now);
    this.NoteRecent(proxy.GetEntityID(), now, guided);
    // The attack it fires: the host's, as a slowed one is (Time.reds).
    AIWeapon.SetAttackBasedOnTimeDilation(proxy, weapon, shot.attack);
    if guided {
      // From the component it homes on, the miss offset kept.
      let tracked = IPositionProvider.CreatePlacedComponentPositionProvider(component);
      tracked.SetWorldOffset(offset);
      params.targetPosition = aim + offset;
      weapon.AI_ShootAt(tracked, player, proxy, Cast<Uint16>(0), params, Cast<Uint8>(Max(perShot, 1)), 0.0, maxSpread);
      this.m_guided += 1;
      this.Once(n"guided", s"shots: npc \(shot.npc)'s guided round at us fired from its proxy (homing on our V's \(NameToString(component.GetName())), to land: \(!miss))");
    } else {
      weapon.AI_ShootAt(IPositionProvider.CreateStaticPositionProvider(at), null, proxy, Cast<Uint16>(0), params, Cast<Uint8>(Max(perShot, 1)), 0.0, maxSpread);
    }
    WeaponObject.TriggerWeaponEffects(weapon, gamedataFxAction.Shoot);
    AnimationControllerComponent.PushEventToReplicate(weapon, n"Shoot");
    this.SayWorldStop(shot.npc, proxy, weapon, player, aim + offset);
    this.m_fired += 1;
    // The first five of each session, then every tenth.
    if this.m_fired <= 5 || this.m_fired % 10 == 0 {
      TandemNative.LogDebug(s"shots: npc \(shot.npc)'s shot at us fired from its proxy (\(this.m_fired) so far, \(this.m_guided) guided, \(this.m_decidedHits) let land by the time between hits, tbh \(shot.tbh); speed \(shot.factor), catching up x\(shot.boost) for \(shot.boostSeconds) s; the proxies' own: \(this.m_ownShots) shots dropped, \(this.m_ownHits) hits on our V by another path)");
    }
    return true;
  }

  // A grab handed to us (kShotAtMelee): the owner's NPC made it at our
  // puppet, at once (its sweep finds no puppet but by its capsule, research
  // §13.234) or once its sweep found the puppet's capsule there
  // (kShotAtLanded: its boss plays its half with our puppet). Our proxy of
  // that NPC makes it at our V with the AI's own sub action, vanilla's
  // AttackWithWeapon in the proxy's behaviour context: its sweep meets our
  // V, and the hit (its effects kept as the pair's: TandemCombat.HeldInGrab)
  // and the finisher pair are our game's, as vanilla's at its player.
  // False: not ready yet.
  private func Grab(shot: TandemShotAt, proxy: ref<ScriptedPuppet>, player: ref<PlayerPuppet>) -> Bool {
    let record = TweakDBInterface.GetAISubActionAttackWithWeaponRecord(shot.attack);
    if !IsDefined(record) {
      TandemNative.Log(s"shots: npc \(shot.npc)'s grab at us names no attack of the AI here (\(TandemNames.Of(shot.attack))): not made");
      return true;
    }
    let context: ScriptExecutionContext; // assigned on every path
    if !AIHumanComponent.GetScriptContext(proxy, context) {
      this.m_waitingFor = "its proxy's behaviour context";
      return false;
    }
    let weapon: wref<WeaponObject>;
    if !AISubActionAttackWithWeapon_Record_Implementation.GetWeapon(context, record, weapon) {
      this.m_waitingFor = "the weapon its grab is made with, in its proxy's slots";
      return false;
    }
    // The owner's NPC grabs us: so does its proxy, whatever its group says
    // (a friendly attacker's hits are dropped, CheckForQuickExit).
    let agent = proxy.GetAttitudeAgent();
    if IsDefined(agent) && IsDefined(player.GetAttitudeAgent()) && NotEquals(agent.GetAttitudeTowards(player.GetAttitudeAgent()), EAIAttitude.AIA_Hostile) {
      agent.SetAttitudeTowards(player.GetAttitudeAgent(), EAIAttitude.AIA_Hostile);
    }
    // Handed: the one grab a proxy makes (Threats.reds refuses its own).
    proxy.tandemGrabHanded = true;
    let outcome = AISubActionAttackWithWeapon_Record_Implementation.AttackWithWeapon(context, record);
    proxy.tandemGrabHanded = false;
    TandemNative.LogDebug(s"shots: npc \(shot.npc)'s \(TandemNames.Of(shot.attack)) at us made by its proxy, \(Vector4.Distance(proxy.GetWorldPosition(), player.GetWorldPosition())) m from our V: \(EnumInt(outcome))");
    // Decided on its owner's game (kShotAtLanded 8): our V must play its
    // half, which only this grab's finisher plays (Grabs.reds Watch).
    if (shot.flags & 8) != 0 && IsDefined(this.m_grabs) {
      this.m_grabs.Watch(shot.npc, this.Now());
    }
    return true;
  }

  // A probe, per shot (debug): the world between the proxy's muzzle and
  // the point it aims at (a wall, a railing) stops the bullet there, as it
  // stops an NPC's in single player (a scenario's shooter behind a building
  // had none land, 2026-11-22). A Static-only ray: the bullet's own path
  // also ignores the Vs' puppets and breaks glass. Said with what it struck
  // (a world node's or an entity's class, Codeware's GetHitObject), the
  // hit's and the aimed point's heights over the proxy's and our V's feet,
  // and whether our V is down: its every line in b32 came while it was
  // (combat.md §13.207).
  private func SayWorldStop(npc: Uint32, proxy: ref<ScriptedPuppet>, weapon: ref<WeaponObject>, player: ref<PlayerPuppet>, aim: Vector4) -> Void {
    let muzzleAt = weapon.GetMuzzleSlotWorldTransform();
    let muzzle = Transform.GetPosition(muzzleAt);
    if Vector4.IsXYZZero(muzzle) {
      muzzle = weapon.GetWorldPosition();
    }
    let wall: TraceResult;
    if !GameInstance.GetSpatialQueriesSystem(this.m_game).SyncRaycastByCollisionGroup(muzzle, aim, n"Static", wall, true, false) || !TraceResult.IsValid(wall) {
      return;
    }
    let feet = proxy.GetWorldPosition();
    let ours = player.GetWorldPosition();
    let hit = Vector4.Vector3To4(wall.position);
    let struck = TraceResult.GetHitObject(wall);
    let what = IsDefined(struck) ? NameToString(struck.GetClassName()) : "no object";
    let system = this.System();
    let revive = IsDefined(system) ? system.Revive() : null;
    let down = IsDefined(revive) && revive.IsDown();
    TandemNative.LogDebug(s"shots: npc \(npc)'s shot at us stops in the world \(Vector4.Distance(muzzle, hit)) m from its proxy's muzzle (our V \(Vector4.Distance(muzzle, aim)) m away\(down ? ", down" : ""); the muzzle \(muzzle.Z - feet.Z) m over its proxy's feet, the hit \(hit.Z - feet.Z), the aim \(aim.Z - ours.Z) m over our V's; on \(NameToString(wall.material)), \(what))");
  }

  // The time factor of a shot a proxy just fired (-1: none): Time.reds'
  // projectile and attack choices read it on a guest.
  public func FiredFactor(shooter: EntityID) -> Float {
    let i = ArraySize(this.m_firedBy) - 1;
    while i >= 0 {
      if this.m_firedBy[i] == shooter {
        return this.m_firedFactor[i];
      }
      i -= 1;
    }
    return -1.0;
  }

  // A projectile from a proxy's shot is set up: at the shot's speed, faster
  // for a moment so it flies where the host's timeline has it. From its
  // OnProjectileInitialize (job threads, many projectiles at once): the
  // end of its catch-up is queued for the tick (TakeCatchUps).
  public func SetUp(bullet: ref<ItemObject>, shooter: wref<GameObject>) -> Bool {
    if !IsDefined(bullet) || !IsDefined(shooter) {
      return false;
    }
    let i = ArraySize(this.m_firedBy) - 1;
    while i >= 0 && this.m_firedBy[i] != shooter.GetEntityID() {
      i -= 1;
    }
    if i < 0 {
      return false;
    }
    let factor = this.m_firedFactor[i];
    let boost = this.m_firedBoost[i];
    if factor >= 0.999 && boost <= 1.0 {
      return true; // at the game's own speed (its own dilation, if any)
    }
    bullet.SetIndividualTimeDilation(n"tandemTime", factor * boost, 30.0, n"None", n"None", true, false);
    if boost > 1.0 {
      TandemStreaming.QueueObject(TandemObjectKind.CatchUp(), bullet, this.Now() + this.m_firedBoostSeconds[i], factor);
    }
    return true;
  }

  private func FinishCatchUps(now: Float) -> Void {
    for queued in TandemStreaming.TakeObjects(TandemObjectKind.CatchUp()) {
      let bullet = queued.object as ItemObject;
      if IsDefined(bullet) {
        ArrayPush(this.m_boosted, bullet);
        ArrayPush(this.m_boostUntil, queued.a);
        ArrayPush(this.m_boostFactor, queued.b);
      }
    }
    let i = 0;
    while i < ArraySize(this.m_boosted) {
      if now >= this.m_boostUntil[i] {
        let bullet = this.m_boosted[i];
        if IsDefined(bullet) {
          bullet.SetIndividualTimeDilation(n"tandemTime", this.m_boostFactor[i], 30.0, n"None", n"None", true, false);
        }
        ArrayErase(this.m_boosted, i);
        ArrayErase(this.m_boostUntil, i);
        ArrayErase(this.m_boostFactor, i);
      } else {
        i += 1;
      }
    }
  }

  // A hit on our V from a shot this game fired from a proxy (any shot of a
  // proxy that fired at us in the last 3 s: a slowed bullet flies long; 10 s
  // for a guided one's blast, InFlight):
  // ours to apply, not a proxy's own hit to drop (TandemOutcomes
  // .IsProxyComputed). The damage pipeline: it only reads. A hit names no
  // shot, so a proxy's own shot (its AIWeapon.Fire, brain on or off) is
  // dropped before it is fired (ProxyFires).
  public func IsSimulatedHit(hitEvent: ref<gameHitEvent>) -> Bool {
    if !IsDefined(hitEvent) || !IsDefined(hitEvent.attackData) {
      return false;
    }
    if !AttackData.IsRangedOrDirect(hitEvent.attackData.GetAttackType()) {
      return false;
    }
    let from = hitEvent.attackData.GetInstigator();
    if !IsDefined(from) {
      return false;
    }
    let id = from.GetEntityID();
    let blast = TandemShots.IsBlast(hitEvent);
    let now = this.Now();
    let i = 0;
    while i < ArraySize(this.m_recentBy) {
      if this.m_recentBy[i] == id && TandemShots.InFlight(now, this.m_recentAt[i], this.m_recentGuided[i], blast) {
        return true;
      }
      i += 1;
    }
    return false;
  }

  // A proxy fired at us now (the tick): its slot's time, else the ring's
  // next slot (more than RecentSlots() proxies firing at us within 3 s: the
  // first one's later hits read as its own).
  public func NoteRecent(id: EntityID, now: Float, guided: Bool) -> Void {
    let size = ArraySize(this.m_recentBy);
    if size == 0 {
      return;
    }
    let slot = ArrayFindFirst(this.m_recentBy, id);
    if slot < 0 {
      slot = this.m_recentNext % size;
      this.m_recentNext = (slot + 1) % size;
      this.m_recentGuided[slot] = -1.0;
    }
    if guided {
      this.m_recentGuided[slot] = now;
    }
    this.m_recentAt[slot] = now;
    this.m_recentBy[slot] = id;
  }

  // ---- (guest) a proxy's own shots that still reach our V ----

  // Every proxy's AIWeapon.Fire is dropped at its shot (ProxyFires): a
  // proxy fires only the shots its owner hands us (Fire, AI_ShootAt). An NPC
  // gun's shot is hitscan, no round (a projectile only under a global time
  // dilation, AIWeapon.SetAttackBasedOnTimeDilation; research §13.230), and
  // a hit names its shooter, never its shot: the shot is the only place
  // the two are told apart. A proxy's own ranged hit on our V once no shot
  // handed to us can still be in flight (IsSimulatedHit false: InFlight)
  // therefore came by a path that drop does not see; before, such a hit
  // counts as the handed shot's (the `shot rounds` state, SayRounds).
  public static func OwnHitsUnseen() -> Int32 {
    return 3;
  }

  // The state holds: that many own ranged hits reached our V.
  public static func OwnHitsUnseenBy(ownHits: Int32) -> Bool {
    return ownHits >= TandemShots.OwnHitsUnseen();
  }

  // A proxy's own hit dropped on our V (TandemCombat.DropProxyOwn, the
  // damage pipeline).
  // job thread safe: it writes a counter (a scalar, a count lost to a race is harmless) and Once's fixed slots
  public func OwnHit(hitEvent: ref<gameHitEvent>) -> Void {
    if !IsDefined(hitEvent) || !IsDefined(hitEvent.attackData) || !AttackData.IsRangedOrDirect(hitEvent.attackData.GetAttackType()) {
      return;
    }
    this.m_ownHits += 1;
    this.Once(n"ownHitUnseen", s"shots: a proxy's own ranged hit reached our V though its AIWeapon.Fire is dropped (type \(EnumInt(hitEvent.attackData.GetAttackType())), \(this.m_ownShots) of the proxies' own shots dropped so far): another path (said once)");
  }

  // script logic: a degradation entry kept from a counter, no rule of play
  private func SayRounds() -> Void {
    let unseen = TandemShots.OwnHitsUnseenBy(this.m_ownHits);
    if unseen && !this.m_unseen {
      TandemDegraded.State("shot rounds", s"\(this.m_ownHits) of the proxies' own ranged hits reached our V by no AIWeapon.Fire (\(this.m_ownShots) of those dropped at their shot, \(this.m_fired) shots handed to us)");
    }
    this.m_unseen = unseen;
  }

  // A hit on our V from a proxy's shot (DealDamages, Combat.reds): our
  // game's decision. The others show it on our puppet as every hit our V
  // takes (HitTaken, HitsTaken.reds: no ShotHit from a game any more).
  public func Report(hitEvent: ref<gameHitEvent>) -> Void {
    if !IsDefined(hitEvent) || hitEvent.target != GetPlayer(this.m_game) {
      return;
    }
    let from = hitEvent.attackData.GetInstigator();
    let system = this.System();
    let npc = IsDefined(from) && IsDefined(system) ? system.NpcOfProxy(from.GetEntityID()) : 0u;
    if npc != 0u {
      TandemNative.LogDebug(s"shots: npc \(npc)'s shot hit our V (our game's decision)");
    }
  }

  public func End() -> Void {
    // A new session logs its firsts again. The slots stay, emptied.
    this.EmptyLogged();
    this.EmptySlots();
    this.m_handed = false;
    this.m_fired = 0;
    this.m_guided = 0;
    this.m_ownShots = 0;
    this.m_ownHits = 0;
    if this.m_unseen {
      this.m_unseen = false;
      TandemDegraded.Over("shot rounds");
    }
    ArrayClear(this.m_waiting);
    ArrayClear(this.m_waitingSince);
    ArrayClear(this.m_firedBy);
    ArrayClear(this.m_firedFactor);
    ArrayClear(this.m_firedBoost);
    ArrayClear(this.m_firedBoostSeconds);
    ArrayClear(this.m_firedTime);
    ArrayClear(this.m_boosted);
    ArrayClear(this.m_boostUntil);
    ArrayClear(this.m_boostFactor);
    ArrayClear(this.m_givenTo);
    ArrayClear(this.m_givenAt);
  }
}

// The host's call on whether its NPC's shot at a guest's puppet may land,
// by the game's rules for a shot at a player (TargetShootComponent
// .ShouldBeHit, final.reds:174004). A puppet is no player there: the group
// coefficient (several shooters at one V each hit it less often, from the
// recent hitters only a player's component records) and the cover one (a V
// behind cover is hit less) were 1, and the base coefficient and the
// difficulty's multiplier were the puppet's NPC record's. Here they are a
// player's: the host's own V's stats and package stand for the guest's
// (the same player record). Out: the group and cover coefficients used.
// Its last hit is kept apart from the component's own: the NPC's vanilla
// shot right after (AIWeapon.Fire, HandleBeingShot, final.reds:158360)
// sets that one by an NPC target's shorter interval, which kept our
// player-rule check from ever passing (every shot at the guest aimed to
// miss while several shooters or cover lengthened ours).
@addField(TargetShootComponent)
public let m_tandemLastHit: Float;

@addMethod(TargetShootComponent)
// `why`: 0 it may land or the time between hits has not passed, 1 a tech
// weapon's wall, 2 no line of sight (visibility 0), 3 accuracy or distance 0.
// `guest`: the puppet's player (its sight slot, TandemShots.SightOf).
public final func TandemShouldHitAsPlayer(weaponOwner: ref<GameObject>, weapon: ref<WeaponObject>, coefficient: Float, player: ref<GameObject>, guest: Uint32, out group: Float, out cover: Float, out why: Int32) -> Bool {
  let target = this.GetGameObject();
  let game = target.GetGame();
  let stats = GameInstance.GetStatsSystem(game);
  let source = weaponOwner.GetSourceShootComponent();
  group = 1.0;
  cover = 1.0;
  why = 0;
  if !IsDefined(source) {
    return true;
  }
  let puppet = weaponOwner as ScriptedPuppet;
  if IsDefined(puppet) && RPGManager.IsTechPierceEnabled(game, weaponOwner, weapon.GetItemID()) {
    let blocked = puppet.GetSenses().GetVisibilityTraceEndToAgentDist(target);
    if blocked > 0.0 && blocked < 1000000000.0 {
      why = 1;
      return false;
    }
  }
  // Vanilla's GetVisibilityCoefficient on the line of sight a puppet has:
  // the engine keeps no senses trace of a target no player controls, and
  // the NPC's own sight of the puppet stands in (TandemShots.SightOf).
  let read = false;
  let engine = 0.0;
  let seen = false;
  let sight = TandemShots.SightOf(weaponOwner, target, guest, read, engine, seen) * coefficient;
  let visibility = this.TandemVisibilityOf(weapon, sight);
  if coefficient > 0.0 && visibility <= 0.0 {
    why = 2;
    return false;
  }
  let accuracy = stats.GetStatValue(Cast<StatsObjectID>(weaponOwner.GetEntityID()), gamedataStatType.Accuracy);
  let distance = this.GetDistanceCoefficient(weapon, target.GetWorldPosition());
  if accuracy == 0.0 || distance == 0.0 {
    why = 3;
    return false;
  }
  let own = player.GetTargetShootComponent();
  let pack = IsDefined(own) ? own.GetPackageName() : this.GetPackageName();
  group = this.GetGroupCoefficient(weaponOwner);
  if Equals(RPGManager.GetItemType(weapon.GetItemID()), gamedataItemType.Wea_HeavyMachineGun) {
    group = LerpF(TweakDBInterface.GetFloat(TDBID.Create(pack + ".HMGGroupMultiplier"), 1.0), 1.0, group);
  }
  if !source.CanSeeSecondaryPointOfTarget(target) {
    // Read into a local: vanilla keeps it in this component's m_weaponRecord,
    // which several NPCs' shots at one target may write at once (research
    // re.md §13.463).
    let gun = TweakDBInterface.GetWeaponItemRecord(ItemID.GetTDBID(weapon.GetItemID()));
    let smart = IsDefined(gun) && IsDefined(gun.Evolution()) && Equals(gun.Evolution().Type(), gamedataWeaponEvolution.Smart);
    cover = TweakDBInterface.GetFloat(TDBID.Create(pack + (smart ? ".coverVsSmartWeaponsMultiplier" : ".coverVsNormalWeaponsMultiplier")), 1.0);
  }
  let field = ".normalModeMultiplier";
  switch GameInstance.GetStatsDataSystem(game).GetDifficulty() {
    case gameDifficulty.Story:
      field = ".storyModeMultiplier";
      break;
    case gameDifficulty.Easy:
      field = ".easyModeMultiplier";
      break;
    case gameDifficulty.VeryHard:
      field = ".hardModeMultiplier";
      break;
    default:
      break;
  }
  let between = TweakDBInterface.GetFloat(TDBID.Create(pack + field), 1.0)
    * stats.GetStatValue(Cast<StatsObjectID>(player.GetEntityID()), gamedataStatType.TBHsBaseCoefficient)
    * stats.GetStatValue(Cast<StatsObjectID>(weaponOwner.GetEntityID()), gamedataStatType.TBHsBaseSourceMultiplierCoefficient)
    * (1.0 / accuracy) * distance * visibility * group * cover
    * source.GetLineOfSightTBHModifier(target);
  let now = EngineTime.ToFloat(GameInstance.GetSimTime(game));
  if now - this.m_tandemLastHit < between {
    return false;
  }
  this.m_tandemLastHit = now;
  this.InsertRecentHitter(weaponOwner);
  return true;
}

// Vanilla's GetVisibilityCoefficient (final.reds 2.51:158504) on a line of
// sight given: 0 for none, else its weapon type's curve.
// script logic: vanilla's own table of curves by weapon type, as it is
@addMethod(TargetShootComponent)
public final func TandemVisibilityOf(weapon: ref<WeaponObject>, sight: Float) -> Float {
  if sight == 0.0 {
    return 0.0;
  }
  switch RPGManager.GetItemType(weapon.GetItemID()) {
    case gamedataItemType.Wea_AssaultRifle:
      return this.GetVisibilityCoefficientFromCurve(n"assault_rifle_visibility_coefficient", sight);
    case gamedataItemType.Wea_ShotgunDual:
      return this.GetVisibilityCoefficientFromCurve(n"dual_shotgun_visibility_coefficient", sight);
    case gamedataItemType.Wea_Handgun:
      return this.GetVisibilityCoefficientFromCurve(n"handgun_visibility_coefficient", sight);
    case gamedataItemType.Wea_HeavyMachineGun:
      return this.GetVisibilityCoefficientFromCurve(n"hmg_visibility_coefficient", sight);
    case gamedataItemType.Wea_LightMachineGun:
      return this.GetVisibilityCoefficientFromCurve(n"lmg_visibility_coefficient", sight);
    case gamedataItemType.Wea_PrecisionRifle:
      return this.GetVisibilityCoefficientFromCurve(n"precision_rifle_visibility_coefficient", sight);
    case gamedataItemType.Wea_Revolver:
      return this.GetVisibilityCoefficientFromCurve(n"revolver_visibility_coefficient", sight);
    case gamedataItemType.Wea_Shotgun:
      return this.GetVisibilityCoefficientFromCurve(n"shotgun_visibility_coefficient", sight);
    case gamedataItemType.Wea_SubmachineGun:
      return this.GetVisibilityCoefficientFromCurve(n"smg_visibility_coefficient", sight);
    case gamedataItemType.Wea_SniperRifle:
      return this.GetVisibilityCoefficientFromCurve(n"sniper_rifle_visibility_coefficient", sight);
    default:
      return this.GetVisibilityCoefficientFromCurve(n"assault_rifle_visibility_coefficient", sight);
  }
}

// A shot at a V or a puppet: does it land, and where is it aimed if not. In a
// session our own way through, by the game's rules (its own ShouldBeHit and
// CalculateMissOffset decide): the game keeps the last shooter's gun and
// character record in this component, and several NPCs' shots at one target
// write them at once. The engine's store is not atomic, so the old record
// loses a reference too many (research re.md §13.463: measured on V's
// component; the leading cause of the crash of 2026-12-23, not shown to have
// caused it). Here each shot reads its shooter's records into locals and
// leaves the component's alone. With no session the game's own runs.
// job thread safe: it keeps nothing of ours; the last hit's time and the recent hitters are the engine's natives, called as the game calls them
@wrapMethod(TargetShootComponent)
public final func HandleBeingShot(weaponOwner: wref<GameObject>, weapon: wref<WeaponObject>, shootAtPoint: Vector4, maxSpread: Float, coefficientMultiplier: Float, out miss: Bool) -> Vector4 {
  if !TandemNative.IsStarted() {
    return wrappedMethod(weaponOwner, weapon, shootAtPoint, maxSpread, coefficientMultiplier, miss);
  }
  let straight = Vector4(0.0, 0.0, 0.0, 0.0);
  if !this.IsTimeBetweenHitsEnabled() {
    return straight;
  }
  let gun = TweakDBInterface.GetWeaponItemRecord(ItemID.GetTDBID(weapon.GetItemID()));
  miss = !this.ShouldBeHit(weaponOwner, weapon, gun, coefficientMultiplier);
  if miss {
    return this.HandleMissed(weaponOwner, weapon, shootAtPoint, maxSpread);
  }
  this.SetLastHitTime(EngineTime.ToFloat(GameInstance.GetSimTime(this.GetGameObject().GetGame())));
  if this.GetGameObject().IsPlayer() {
    this.InsertRecentHitter(weaponOwner);
  }
  return straight;
}

// Where a shot that must miss goes (HandleBeingShot above, whose own gun's
// record the game takes from the component).
// job thread safe: it only reads
@wrapMethod(TargetShootComponent)
private final func HandleMissed(weaponOwner: wref<GameObject>, weapon: wref<WeaponObject>, shootAtPoint: Vector4, maxSpread: Float) -> Vector4 {
  if !TandemNative.IsStarted() {
    return wrappedMethod(weaponOwner, weapon, shootAtPoint, maxSpread);
  }
  // An NPC's miss may be raised by its record's height, when its gun's
  // record allows it too; a turret's has none.
  let raised = false;
  let height = 0.0;
  let lowCover = false;
  let npc = weaponOwner as ScriptedPuppet;
  if IsDefined(npc) {
    let gun = TweakDBInterface.GetWeaponItemRecord(ItemID.GetTDBID(weapon.GetItemID()));
    let kind = TweakDBInterface.GetCharacterRecord(npc.GetRecordID());
    if IsDefined(kind) {
      height = kind.ForcedTBHZOffset();
      raised = IsDefined(gun) && gun.UseForcedTBHZOffset() && kind.UseForcedTBHZOffset();
    }
    lowCover = Equals(AICoverHelper.GetCurrentCoverStance(npc), n"Low");
  }
  return this.CalculateMissOffset(weaponOwner, weapon, shootAtPoint, maxSpread, raised, height, lowCover);
}

// The NPC's own sight of each remote V's puppet (index player - 1), for
// its shots at them (TandemShots.SightOf): since when it has seen it (-1
// not now, combat::PuppetSeenSince) and when it last did, on the sim
// clock. Sized and written each round we share the NPC (TandemShots.Look,
// the tick), read by AIWeapon.Fire's job threads.
@addField(ScriptedPuppet)
public let tandemSeenSince: array<Float>;

@addField(ScriptedPuppet)
public let tandemSeenLast: array<Float>;

// A proxy making the grab its owner handed us (Shots.reds Grab), for the
// length of that call: the one grab of a proxy that Threats.reds lets start
// (combat::RefusesProxyGrab).
@addField(ScriptedPuppet)
public let tandemGrabHanded: Bool;
