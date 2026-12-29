// Fights against the host's NPCs (docs/architecture/combat.md, milestone 5).
//
// On a guest every NPC is a proxy of the host's. When our V hits one, the
// game's damage pipeline runs as usual (aim, weapon, perks, the proxy's
// armour: same record, same stats) up to the point where it would take the
// health away. There, the damage is computed without being applied
// (StatPoolsManager.ApplyDamage with forReal false, what the game itself
// does on a client) and sent to the host, which applies it to the real NPC;
// the health and the death come back (Npcs.reds). The hit still shows here at
// once: hit marker, damage numbers, the proxy's hit reaction. The skill XP
// the hit earns is queued here, as the game does when it applies damage.
//
// The other way round, one of the host's NPCs hitting a guest's puppet: the
// host's game runs the attacker's side of the hit (the NPC's attack, weapon,
// stats, range) and skips every stage of the target's side for the puppet
// (resistances, dodge, evasion, mitigation, the player multiplier, target
// modifiers and armour, block and deflect: the wraps at the end of this
// file). DealDamages sends what is left as PlayerHit to that player's game,
// which runs the hit on its own V (PlayerHitEvent) with the NPC's proxy as
// the attacker and skips the attacker's stages instead (ConvertDPSToHitDamage,
// CalculateSourceModifiers, ProcessEffectiveRange): each side is applied
// once, by the game that owns it (docs/research/engine-knowledge.md §13.12).
//
// What a hit does besides health (poise, non-lethal, the 1 HP cap, the hit
// reaction, wounds), the difficulty and area effects: Outcomes.reds.

public abstract class TandemCombat {
  public static func System(game: GameInstance) -> ref<TandemSystem> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemSystem") as TandemSystem;
  }

  public static func ProxyNpc(game: GameInstance, target: wref<GameObject>) -> Uint32 {
    if !IsDefined(target) {
      return 0u;
    }
    let system = TandemCombat.System(game);
    return IsDefined(system) ? system.NpcOfProxy(target.GetEntityID()) : 0u;
  }

  public static func PuppetPlayer(game: GameInstance, target: wref<GameObject>) -> Uint32 {
    if !IsDefined(target) {
      return 0u;
    }
    let system = TandemCombat.System(game);
    return IsDefined(system) ? system.PlayerOfPuppet(target.GetEntityID()) : 0u;
  }

  // A hit on a remote player's puppet whose target's side is that player's
  // game's (every stage of it is skipped here): an NPC's we run (any game,
  // regions.md), the host's world's other than a proxy's (its devices,
  // turrets); on any game, our V's under friendly fire (Outcomes.reds).
  public static func OnPuppet(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Bool {
    return TandemCombat.PuppetPlayer(game, hitEvent.target) != 0u && (TandemCombat.OursToSend(game, hitEvent) || TandemOutcomes.IsOurHit(game, hitEvent));
  }

  // A hit whose attacker's side this game computes: an NPC we run, or (the
  // host) anything of its world that is not a proxy of another game's NPC.
  public static func OursToSend(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Bool {
    return TandemOwn.Hit(game, hitEvent) || (TandemNative.IsHost() && !TandemOwn.ProxyHit(game, hitEvent));
  }

  // A hit someone else's game computed the attacker's side of, run on our
  // V here: the host's NPC's (PlayerHitEvent), another V's area effect.
  public static func IsForwarded(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Bool {
    let system = TandemCombat.System(game);
    return IsDefined(system) && system.IsForwardedHit(hitEvent);
  }

  // Markers our game leaves on a target so that our V is paid its XP or
  // reward once (RPGManager.AwardExperienceFromQuickhack, final.reds:37296;
  // EffectExecutor_GivePlayerReward, :523580): each player's own business.
  // On the host's NPC they would take the same XP away from the host's V.
  public static func IsOwnMarker(effect: TweakDBID) -> Bool {
    return effect == t"BaseStatusEffect.QuickhackExpHarvested" || effect == t"BaseStatusEffect.UtilityGrenadeRewardHarvested";
  }

  public static func Flags(hitEvent: ref<gameHitEvent>) -> Int32 {
    let flags = 0;
    if hitEvent.attackData.HasFlag(hitFlag.WeakspotHit) || hitEvent.attackData.HasFlag(hitFlag.Headshot) {
      flags += 1;
    }
    if hitEvent.attackData.HasFlag(hitFlag.CriticalHit) {
      flags += 2;
    }
    if AttackData.IsMelee(hitEvent.attackData.GetAttackType()) {
      flags += 4;
    }
    if hitEvent.attackData.HasFlag(hitFlag.Kill) {
      flags += 8;
    }
    if hitEvent.attackData.HasFlag(hitFlag.IgnoreDifficulty) {
      flags += 16;
    }
    if hitEvent.attackData.HasFlag(hitFlag.CannotKillPlayer) {
      flags += 32;
    }
    return flags;
  }

  // ---- host: our NPCs' hits on a guest's puppet ----

  // Which hits on a puppet go to its player: an NPC's (not a device's or a
  // car's: below), not a V's (players do not hurt each other), and not the damage
  // ticks of a status effect on the puppet (the player's game runs its own
  // copy of the effect, from the attack that put it there).
  public static func ForwardsToPlayer(hitEvent: ref<gameHitEvent>, game: GameInstance) -> Bool {
    if AttackData.IsDoT(hitEvent.attackData) {
      return false;
    }
    // A device's (a turret, a mine, a barrel going up): the player's own
    // game runs its copy of the device against its own V (Devices.reds).
    if TandemDevices.IsDeviceHit(hitEvent) {
      return false;
    }
    // A vehicle running into the puppet: the player's game runs its copy of
    // the car into its own V (vanilla's OnCarHitPlayer, Wheels.reds
    // CausedElsewhere), the victim's game's to decide; forwarded too, it was
    // hit twice. Nor what it does to who rides in a car it runs into.
    if TandemCombat.IsVehicleCollision(hitEvent) || TandemCombat.IsPassengersCrash(hitEvent) {
      return false;
    }
    let from = hitEvent.attackData.GetInstigator();
    return !IsDefined(from) || (!from.IsPlayer() && TandemCombat.PuppetPlayer(game, from) == 0u);
  }

  // A vehicle's collision with what it ran into (GameObject.OnVehicleHit
  // queues it as Attacks.VehicleCollision; a V run over takes
  // Attacks.CarHitPlayer instead, from PlayerPuppet.OnCarHitPlayer).
  public static func IsVehicleCollision(hitEvent: ref<gameHitEvent>) -> Bool {
    let definition = hitEvent.attackData.GetAttackDefinition();
    if !IsDefined(definition) {
      return false;
    }
    let record = definition.GetRecord();
    return IsDefined(record) && record.GetID() == t"Attacks.VehicleCollision";
  }

  // What a crash does to whoever rides in the car that was hit
  // (VehicleComponent.DamagePassengerInCollision; the hit goes through that
  // car too). A partner's V in our copy of its car is an NPC to our game, which
  // gives it an NPC's share: 6410 health points at 7.4 m/s, to the V and to its
  // bike, which blew up (wheels-shove-bike 2026-12-27). Its own game crashes
  // its own car, with its V in it.
  public static func IsPassengersCrash(hitEvent: ref<gameHitEvent>) -> Bool {
    let definition = hitEvent.attackData.GetAttackDefinition();
    let record: wref<Attack_Record> = null;
    if IsDefined(definition) {
      record = definition.GetRecord();
    }
    if !IsDefined(record) {
      return false;
    }
    let id = record.GetID();
    return id == t"Attacks.NPCCarInCollision" || id == t"Attacks.PlayerCarInCollision";
  }

  // The attacker's side of the hit, as our game computed it, to the player.
  public static func SendPlayerHit(game: GameInstance, victim: Uint32, hitEvent: ref<gameHitEvent>, pierce: Float) -> Void {
    // A player in another world (Elsewhere.reds) is not here to be hurt.
    if TandemElsewhere.IsElsewhere(game, victim) {
      TandemNative.Log(s"combat: hit on player \(victim)'s puppet not sent: they are in another world");
      return;
    }
    let from = hitEvent.attackData.GetInstigator();
    let system = TandemCombat.System(game);
    let npc = IsDefined(from) && IsDefined(system) ? system.SharedNpcOf(from.GetEntityID()) : 0u;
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
    let values = hitEvent.attackComputed;
    let physical = values.GetAttackValue(gamedataDamageType.Physical);
    let thermal = values.GetAttackValue(gamedataDamageType.Thermal);
    let electric = values.GetAttackValue(gamedataDamageType.Electric);
    let chemical = values.GetAttackValue(gamedataDamageType.Chemical);
    let flags = TandemCombat.Flags(hitEvent) + (TandemEnemyDamage.Struck(game, hitEvent, false) ? 64 : 0);
    TandemNative.SendPlayerHit(victim, npc, physical, thermal, electric, chemical, EnumInt(hitEvent.attackData.GetAttackType()), flags, pierce, hitEvent.hitPosition, hitEvent.hitDirection, attackId, weaponId);
    TandemNative.LogDebug(s"combat: \(IsDefined(from) ? TandemNames.Of(GameObject.GetTDBID(from)) : "?") (npc \(npc)) hit player \(victim)'s puppet: \(physical) physical, \(thermal) thermal, \(electric) electric, \(chemical) chemical, type \(EnumInt(hitEvent.attackData.GetAttackType())), flags \(flags), sent to their game");
  }

  // ---- guest: the host's NPCs' hits on our V ----

  // The hit the host's NPC made, as a hit on our own V: the NPC's attack
  // (its record: hit reaction, status effects it applies, attack type) from
  // its proxy, with the damage the host's game computed for the attacker's
  // side. Our damage system then runs the target's side by our game's rules.
  public static func PlayerHitEvent(game: GameInstance, hit: TandemPlayerHit, proxy: ref<ScriptedPuppet>) -> ref<gameHitEvent> {
    let player = GetPlayer(game);
    if !IsDefined(player) {
      return null;
    }
    let record = TandemCombat.AttackRecord(game, hit.attack, (hit.flags & 4) != 0);
    // Armour and the one-shot cap only apply with an attacking weapon: the
    // proxy's own if it holds one, else ours stands in (its armour
    // penetration is replaced by the host's: GetArmorPenetrationValue).
    let weapon: wref<WeaponObject>;
    if IsDefined(proxy) {
      weapon = ScriptedPuppet.GetActiveWeapon(proxy);
    }
    if !IsDefined(weapon) {
      weapon = GameObject.GetActiveWeapon(player);
    }
    // No proxy (the NPC is not shared with us): no attacker, our V as the
    // source (a hit with no source is dropped: CheckForQuickExit).
    let source: ref<GameObject> = player;
    let at = Vector4(hit.x, hit.y, hit.z, 1.0);
    if IsDefined(proxy) {
      source = proxy;
      at = proxy.GetWorldPosition();
    }
    // A blast's damage falls off from its attack position: the host's NPC's
    // already did, at the blast. From the thrower's place (12 m off) the
    // falloff left nothing, vanilla's no_valid_damage (npcs-blast-guest,
    // 2026-11-29): the blast's hit is at the hit's place.
    if AttackData.IsExplosion(IntEnum<gamedataAttackType>(hit.attackType)) {
      at = Vector4(hit.x, hit.y, hit.z, 1.0);
    }
    let context: AttackInitContext;
    context.record = record;
    context.instigator = proxy;
    context.source = source;
    context.weapon = weapon;
    let event = new gameHitEvent();
    event.attackData = new AttackData();
    event.target = player;
    event.hitPosition = Vector4(hit.x, hit.y, hit.z, 1.0);
    event.hitDirection = Vector4(hit.dx, hit.dy, hit.dz, 0.0);
    event.attackData.SetAttackDefinition(IAttack.Create(context));
    event.attackData.SetInstigator(proxy);
    event.attackData.SetSource(source);
    event.attackData.SetWeapon(weapon);
    event.attackData.SetAttackType(IntEnum<gamedataAttackType>(hit.attackType));
    event.attackData.SetAttackPosition(at);
    // The host's NPC was hostile to us: whatever our proxy's attitude, the
    // friendly-fire check (CheckForQuickExit) must not drop it.
    event.attackData.AddFlag(hitFlag.FriendlyFire, n"tandem_npc_hit");
    if (hit.flags & 1) != 0 {
      event.attackData.AddFlag(hitFlag.WeakspotHit, n"tandem_npc_hit");
    }
    if (hit.flags & 2) != 0 {
      event.attackData.AddFlag(hitFlag.CriticalHit, n"tandem_npc_hit");
    }
    if (hit.flags & 8) != 0 {
      event.attackData.AddFlag(hitFlag.Kill, n"tandem_npc_hit");
    }
    // The attack's own rules for its target (a story-mode exception, a brawl
    // that leaves 1 HP: ApplyDamageSingle's CannotKillPlayer).
    if (hit.flags & 16) != 0 {
      event.attackData.AddFlag(hitFlag.IgnoreDifficulty, n"tandem_npc_hit");
    }
    if (hit.flags & 32) != 0 {
      event.attackData.AddFlag(hitFlag.CannotKillPlayer, n"tandem_npc_hit");
    }
    event.tandemByEnemy = (hit.flags & 64) != 0;
    event.attackComputed = new gameAttackComputed();
    event.attackComputed.SetAttackValue(hit.physical, gamedataDamageType.Physical);
    event.attackComputed.SetAttackValue(hit.thermal, gamedataDamageType.Thermal);
    event.attackComputed.SetAttackValue(hit.electric, gamedataDamageType.Electric);
    event.attackComputed.SetAttackValue(hit.chemical, gamedataDamageType.Chemical);
    return event;
  }

  // The armour penetration the host sent with a forwarded hit (it is the
  // NPC's weapon's, which this game may not have).
  public static func ForwardedPierce(game: GameInstance, hitEvent: ref<gameHitEvent>, out pierce: Float) -> Bool {
    let system = TandemCombat.System(game);
    return IsDefined(system) && system.ForwardedPierce(hitEvent, pierce);
  }

  // The attack a hit from another game names, as our game knows it. One
  // our game lacks (a mod's, or none from a mock player) is stood in by a
  // shove or a plain bullet, which only names the hit: the stand-in's own
  // multiplier for a V as target is not applied
  // (ProcessPlayerIncomingDamageMultiplier) and the damage stays at most
  // the sender's (CapForwarded). Each unknown record is logged once a
  // session with its stand-in (TandemNpcs.NoteStandIn).
  public static func AttackRecord(game: GameInstance, attack: TweakDBID, melee: Bool) -> ref<Attack_Record> {
    let record = TweakDBInterface.GetAttackRecord(attack);
    if IsDefined(record) {
      return record;
    }
    let standIn = melee ? t"Attacks.ForwardPush" : t"Attacks.REMOVE_BulletWithDamage";
    let system = TandemCombat.System(game);
    if IsDefined(system) && IsDefined(system.Npcs()) {
      system.Npcs().NoteStandIn(attack, standIn);
    }
    return TweakDBInterface.GetAttackRecord(standIn);
  }

  public static func IsStandIn(record: ref<Attack_Record>) -> Bool {
    if !IsDefined(record) {
      return false;
    }
    let id = record.GetID();
    return id == t"Attacks.ForwardPush" || id == t"Attacks.REMOVE_BulletWithDamage";
  }

  // An attack whose record sets a V's damage itself, from the V's health
  // (an explosion's fixed share, a grenade's per-difficulty damage:
  // ProcessPlayerFixedPercentageOverride, ProcessGrenadeExplosionDamageToPlayer,
  // final.reds 85107, 85250): our game's rule, whatever the sender computed.
  public static func SetsPlayerDamage(record: ref<Attack_Record>) -> Bool {
    let effect = record as Attack_GameEffect_Record;
    if !IsDefined(effect) {
      return false;
    }
    let flags = effect.HitFlags();
    return ArrayContains(flags, "OverridePlayerDamageWithFixedPercentage") || ArrayContains(flags, "PlayerGrenadeDamageOverride");
  }

  // A hit another game computed takes at most what it sent, per damage
  // type: our game's rules for our V (armour, resistances, block, perks, the
  // one-shot cap) may lower it, and raise it only where they mean to for a V
  // as target: the attack's own multiplier for players (a record we know),
  // the police's, an explosion's fixed share (SetsPlayerDamage). A stand-in
  // record's never (a 10-physical melee hit through Attacks.ForwardPush took
  // 392.96, 2026-11-21). The margin: 1 %, and the 1 point vanilla's
  // resistances and armour leave of each type. With no weapon our game
  // skips its one-shot cap (ProcessOneShotProtection, final.reds 85069):
  // applied here for an NPC's hit, as it would be with one.
  public static func CapForwarded(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Void {
    let system = TandemCombat.System(game);
    let sent: array<Float>;
    if !IsDefined(system) || !system.ForwardedSent(hitEvent, sent) {
      return;
    }
    let record = hitEvent.attackData.GetAttackDefinition().GetRecord();
    let standIn = TandemCombat.IsStandIn(record);
    if !standIn && TandemCombat.SetsPlayerDamage(record) {
      return;
    }
    let multiplier = IsDefined(record) && !standIn ? record.PlayerIncomingDamageMultiplier() : 1.0;
    let allowance = TandemCombatRules.Allowance(PreventionSystem.GetDamageToPlayerMultiplier(game), multiplier);
    let had = hitEvent.attackComputed.GetTotalAttackValue(gamedataStatPoolType.Health);
    let values = hitEvent.attackComputed.GetAttackValues();
    // (A stand-in's own damage means nothing: Attacks.REMOVE_BulletWithDamage
    // computed 1 for a 20-point area hit, combat-friendly-fire, 2026-11-22:
    // the sender's word is the hit. combat::CapForwarded.)
    let allowed = TandemEnemyDamage.Sent(hitEvent, sent);
    let capped = TandemCombatRules.CapForwarded(values, allowed, standIn, allowance, TandemCombat.OneShotOf(game, hitEvent));
    hitEvent.attackComputed.SetAttackValues(capped);
    let now = hitEvent.attackComputed.GetTotalAttackValue(gamedataStatPoolType.Health);
    if now < had - 0.01 {
      TandemNative.LogDebug(s"combat: forwarded hit on our V capped: \(had) -> \(now) damage (\(standIn ? "a stand-in attack" : "the attack's own record"))");
    }
  }

  // A forwarded hit's damage as our pipeline starts (ConvertDPSToHitDamage):
  // the attacker's side is the sender's. An area attack queued from a script
  // (Attacks.FragGrenade from the host's NPC) came to that step with none,
  // before any script stage ran, so ModifyHitData flagged it no_valid_damage
  // (npcs-blast-guest, b32; §13.200): it gets the sender's values back, and
  // our game's rules for a V as target go on from there (the grenade's
  // per-difficulty share of our health, ProcessGrenadeExplosionDamageToPlayer).
  public static func StartForwarded(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Void {
    let system = TandemCombat.System(game);
    let sent: array<Float>;
    if !IsDefined(system) || !system.ForwardedSent(hitEvent, sent) {
      return;
    }
    let had = hitEvent.attackComputed.GetTotalAttackValue(gamedataStatPoolType.Health);
    let values = TandemCombatRules.StartForwarded(hitEvent.attackComputed.GetAttackValues(), sent);
    hitEvent.attackComputed.SetAttackValues(values);
    let now = hitEvent.attackComputed.GetTotalAttackValue(gamedataStatPoolType.Health);
    if now > had + 0.01 {
      TandemNative.LogDebug(s"combat: a forwarded hit on our V had no damage as its pipeline started (type \(EnumInt(hitEvent.attackData.GetAttackType())), attack position \(Vector4.Distance(hitEvent.attackData.GetAttackPosition(), hitEvent.target.GetWorldPosition())) m from our V): the sender's \(now) given back");
    }
  }

  // A proxy's handed shot on the car we drive (combat::NpcShotOnCar).
  public static func HandedShotOnCar(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Bool {
    let car = hitEvent.target as VehicleObject;
    let wheels = IsDefined(car) ? TandemWheelsSync.Of(game) : null;
    return IsDefined(wheels) && wheels.NpcShotOn(car, hitEvent, TandemCombat.System(game), TandemShots.Of(game)) == 1;
  }

  // A tick on our V of what another game's NPC left on it: that NPC (0: no
  // such tick).
  public static func ProxyTick(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Uint32 {
    return TandemOutcomes.TicksOnUs(game, hitEvent) ? TandemCombat.ProxyNpc(game, hitEvent.attackData.GetInstigator()) : 0u;
  }

  // Guest: a proxy's own hit, dropped (DealDamages). What it hit and how: a
  // proxy's shot at our V that lands is ours (Shots.IsSimulatedHit), never
  // dropped (boss-animals' HMG, 2026-11-29: 283 shots to land, none on our
  // V, 18 hits dropped).
  public static func DropProxyOwn(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Void {
    let player = GetPlayer(game);
    let ourV = hitEvent.target == player;
    let held = ourV && GameInstance.GetWorkspotSystem(game).IsActorInWorkspot(player);
    TandemNative.LogDebug(s"combat: a proxy's own hit dropped (the host's NPC is the one that attacks): on \(ourV ? "our V" : EntityID.ToDebugStringDecimal(hitEvent.target.GetEntityID())), type \(EnumInt(hitEvent.attackData.GetAttackType()))\(held ? ", our V in a workspot not tagged Grab" : "")");
    // A shot of its own on our V: its AIWeapon.Fire is dropped, so it came
    // another way (the `shot rounds` state, Shots.reds).
    let shots = ourV ? TandemShots.Of(game) : null;
    if IsDefined(shots) {
      shots.OwnHit(hitEvent);
    }
  }

  // Guest: a proxy's own hit on our V while our V is held in a paired grab
  // (a workspot tagged Grab: vanilla's mark, TemporaryUnequipDecisions,
  // final.reds 545452). A boss's grab pairs it with its victim; the owner's
  // game cannot pair it with our puppet (nothing of the grab reached the
  // puppet there: boss-animals, boss-sasquatch), so the pair plays on our
  // game alone, our V and the proxy, and its blows are dealt here, as
  // vanilla deals them to its V (combat::KeepsProxyHit, research §13.206).
  // Of a grab its owner decided (kShotAtLanded) only the grab itself is
  // kept: the pair's blows are the owner's, sent as hits (Grabs.reds
  // PairHit, combat::KeepsPairBlow).
  public static func PairedBlow(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Bool {
    let player = GetPlayer(game);
    if !IsDefined(player) {
      return false;
    }
    let onOurV = hitEvent.target == player;
    let grabbed = onOurV && TandemCombat.HeldInGrab(player, hitEvent);
    let shots = TandemShots.Of(game);
    let grabs = IsDefined(shots) ? shots.Grabs() : null;
    let decided = IsDefined(grabs) && grabs.Decided(TandemCombat.ProxyNpc(game, hitEvent.attackData.GetInstigator()));
    return TandemCombatRules.KeepsPairBlow(onOurV, grabbed, TandemCombat.IsGrabAttack(hitEvent), decided);
  }

  // Guest: a hit its owner sent from an NPC whose grab it decided at us
  // (a pair's blow, combat::PairBlow): held here, at most our V's health
  // points left (`health`: a finisher's last blow kills anything, 261538
  // points from Cerberus, boss-grab-owner 2026-12-21); the owner's pair
  // holding our puppet but not our V here, nothing. Said in the hit's line
  // ("" for any other hit).
  public static func CapPairBlow(game: GameInstance, hitEvent: ref<gameHitEvent>, health: Float) -> String {
    let npc = TandemCombat.ProxyNpc(game, hitEvent.attackData.GetInstigator());
    let shots = TandemShots.Of(game);
    let grabs = IsDefined(shots) ? shots.Grabs() : null;
    if npc == 0u || !IsDefined(grabs) {
      return "";
    }
    let held = grabs.Decided(npc);
    let ownersPair = !held && grabs.OwnersPair(npc);
    if !held && !ownersPair {
      return "";
    }
    let had = hitEvent.attackComputed.GetTotalAttackValue(gamedataStatPoolType.Health);
    let values = hitEvent.attackComputed.GetAttackValues();
    hitEvent.attackComputed.SetAttackValues(TandemCombatRules.PairBlow(values, health, held, ownersPair));
    let now = hitEvent.attackComputed.GetTotalAttackValue(gamedataStatPoolType.Health);
    if !held {
      return s" (npc \(npc)'s pair holds our puppet on its owner's game, not our V here: its blow of \(had) dropped)";
    }
    let capped = now < had - 0.01 ? s", \(had) capped to our V's health left" : "";
    return s" (a paired grab's blow, sent by its owner\(capped))";
  }

  // Said with a paired grab's blow kept here (PairedBlow): whose grab it is.
  public static func PairedBlowOf(game: GameInstance, hitEvent: ref<gameHitEvent>) -> String {
    let shots = TandemShots.Of(game);
    let grabs = IsDefined(shots) ? shots.Grabs() : null;
    if IsDefined(grabs) && grabs.Decided(TandemCombat.ProxyNpc(game, hitEvent.attackData.GetInstigator())) {
      return "its owner's grab, made by its proxy here as handed";
    }
    return "dealt by its proxy here: the owner's game holds no pair with our puppet";
  }

  // Guest: our V is in a proxy's paired grab for this hit of it
  // (combat::InPairedGrab): our V's workspot is tagged Grab, or the hit is
  // the grab itself (its attack named NPCGrabAttack: the Sasquatch
  // archetype's SpecialGrabAttackNetwatcher, Cerberus's grabs; the effects
  // it puts on our V start the pair), or our V still wears an effect with
  // gameplay that this proxy's grab put on it (SasquatchGrabAttackEffect,
  // whose continuous attacks are the pair's blows: research §13.208). The
  // grab's effects were dropped as a proxy's own (boss-animals,
  // 2026-12-05 16:31), so the boss never saw its mark and grabbed again.
  public static func HeldInGrab(player: ref<PlayerPuppet>, hitEvent: ref<gameHitEvent>) -> Bool {
    let grabAttack = TandemCombat.IsGrabAttack(hitEvent);
    let by = TandemCombat.InstigatorOf(hitEvent);
    let now = EngineTime.ToFloat(GameInstance.GetEngineTime(player.GetGame()));
    if grabAttack {
      player.tandemGrabbedBy = by;
      player.tandemGrabbedAt = now;
    }
    // Only while the grab's pair can last (its effects' blows, seconds): the
    // host's own hits make the proxy their instigator too, and an effect of
    // theirs (a bleed, a burn) kept every later hit of the proxy's as the
    // pair's, dealt beside the host's word for it, the rest of the fight.
    let recent = now - player.tandemGrabbedAt < 20.0;
    let held = EntityID.IsDefined(by) && by == player.tandemGrabbedBy && recent && TandemCombat.WearsEffectOf(player, by);
    return TandemCombatRules.InPairedGrab(player.HasWorkspotTag(n"Grab"), grabAttack, held);
  }

  // The hit is a grab (its attack named NPCGrabAttack).
  private static func IsGrabAttack(hitEvent: ref<gameHitEvent>) -> Bool {
    let definition = hitEvent.attackData.GetAttackDefinition();
    let record: wref<Attack_Record> = null;
    if IsDefined(definition) {
      record = definition.GetRecord();
    }
    return IsDefined(record) && Equals(record.AttackName(), n"NPCGrabAttack");
  }

  private static func InstigatorOf(hitEvent: ref<gameHitEvent>) -> EntityID {
    let instigator = hitEvent.attackData.GetInstigator();
    return IsDefined(instigator) ? instigator.GetEntityID() : EntityID.FromHash(0ul);
  }

  // Our V wears an effect with gameplay (no mark) that `by` put on it.
  // From the hit queue's job: the record read as a look would be, never the
  // looks' cache (TandemStatusVisuals.IsMark).
  private static func WearsEffectOf(player: ref<PlayerPuppet>, by: EntityID) -> Bool {
    let visuals = TandemStatusVisuals.Of(player.GetGame());
    for effect in StatusEffectHelper.GetAppliedEffects(player) {
      let worn: wref<StatusEffect_Record> = null;
      if IsDefined(effect) {
        worn = effect.GetRecord();
      }
      if IsDefined(worn) && effect.GetInstigatorEntityID() == by {
        if !IsDefined(visuals) || !TandemStatusVisuals.IsMark(worn.GetID()) {
          return true;
        }
      }
    }
    return false;
  }

  // Guest: whether a stage of a proxy's own hit (IsProxyComputed) runs
  // here: 1 its hit reaction, 2 its status effects and returned damage
  // (combat::RunsProxyHitStage). Its defence (block, parry) is ours; the
  // rest is the owner's word (PlayerHit, NpcEffect).
  public static func RunsProxyStage(game: GameInstance, hitEvent: ref<gameHitEvent>, stage: Int32) -> Bool {
    let player = GetPlayer(game);
    let onOurV = IsDefined(player) && hitEvent.target == player;
    let grabbed = onOurV && TandemCombat.HeldInGrab(player, hitEvent);
    let data = hitEvent.attackData;
    let defended = IsDefined(data) && (data.WasBlocked() || data.WasDeflectedAny());
    if TandemCombatRules.RunsProxyHitStage(stage, onOurV, grabbed, defended) {
      return true;
    }
    TandemNative.LogDebug(s"combat: a proxy's own hit's \(stage == 1 ? "reaction" : "status effects") dropped: on \(onOurV ? "our V" : EntityID.ToDebugStringDecimal(hitEvent.target.GetEntityID())), type \(EnumInt(data.GetAttackType()))");
    return false;
  }

  // The proxy whose weak spot a player's fire hit (0: none).
  public static func SpotNpc(game: GameInstance, spot: ref<WeakspotObject>, hitEvent: ref<gameHitEvent>) -> Uint32 {
    let spotNpc = IsDefined(spot) ? TandemCombat.ProxyNpc(game, spot.GetOwner()) : 0u;
    let shooter = hitEvent.attackData.GetInstigator();
    return spotNpc != 0u && IsDefined(shooter) && shooter.IsPlayer() ? spotNpc : 0u;
  }

  // Our own V's hit on a shared NPC we run (whose kill it is: KillerOf).
  public static func NoteOwnHit(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Void {
    let own = hitEvent.attackData.GetInstigator();
    let system = TandemCombat.System(game);
    if IsDefined(own) && own.IsPlayer() && IsDefined(system) && IsDefined(system.Npcs()) {
      system.Npcs().NoteOwnHit(hitEvent.target.GetEntityID());
    }
  }

  // Guest: our V's hit on a proxy skips the proxy's own invulnerability
  // check (its god mode or IsInvulnerable stat: a boss spawned protected,
  // as its owner's). Flagged DealNoDamage there, the hit ended before
  // DealDamages (DamageSystem.Process returns at once on that flag),
  // unmeasured and unsent: its owner never judged it (boss-cerberus,
  // boss-late-join, research §13.218). Measured and never applied here
  // (DealOnProxy), it goes to the owner, whose pipeline applies its own
  // immortality floor or invulnerability.
  public static func OwnerJudgesProtection(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Bool {
    let npc = TandemCombat.ProxyNpc(game, hitEvent.target);
    let player = GetPlayer(game);
    if npc == 0u || hitEvent.projectionPipeline || !IsDefined(player) || hitEvent.attackData.GetInstigator() != player {
      return false;
    }
    let body = hitEvent.target as ScriptedPuppet;
    if IsDefined(body) && TandemNpcs.Protected(body) {
      TandemNative.LogDebug(s"combat: our hit on proxy \(npc) skips its own god mode: its owner's game judges it");
    }
    return true;
  }

  // A protected proxy (god mode or IsInvulnerable, as its owner's NPC) that
  // took nothing measurable: Cerberus's body has no health at all (its
  // Health stat 0 on both games), and ApplyDamageSingle takes only from a
  // pool above 0, so the hit measured 0 and was never sent (boss-cerberus,
  // research §13.218). What the hit would take goes to the owner, whose
  // game applies its own floor or invulnerability.
  public static func ForOwnerToJudge(npc: Uint32, hitEvent: ref<gameHitEvent>, measured: Float) -> Float {
    let body = hitEvent.target as ScriptedPuppet;
    if measured > 0.0 || !IsDefined(body) || body.IsDead() || !TandemNpcs.Protected(body) {
      return measured;
    }
    let would = hitEvent.attackComputed.GetTotalAttackValue(gamedataStatPoolType.Health);
    TandemNative.LogDebug(s"combat: our hit on protected proxy \(npc) measured nothing here: \(would) to its owner, whose game judges it");
    return MaxF(would, 0.0);
  }

  // Who struck a proxy (combat::Striker): 1 our V (a turret it controls, a
  // car it drives too), 2 an NPC our game runs (its shot, blade, grenade or
  // explosion: the hit names the NPC its instigator), 3 a device whose hit
  // was real here (a turret's shot: copies elsewhere only draw it), 4 a
  // world vehicle whose collisions are ours (one of our world, driven by
  // one of our NPCs or nobody), 0 anyone else (a remote V's puppet, its
  // barrel set off from it everywhere; another proxy; a copy of another
  // game's vehicle: their game's hits).
  public static func StrikerOf(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Int32 {
    let instigator = hitEvent.attackData.GetInstigator();
    let vehicle = hitEvent.attackData.GetSource() as VehicleObject;
    let collision = IsDefined(vehicle) && TandemCombat.IsVehicleCollision(hitEvent);
    let system = TandemCombat.System(game);
    let some = IsDefined(instigator);
    return TandemCombatRules.StrikerOf(some, some && instigator.IsPlayer(), some && TandemCombat.PuppetPlayer(game, instigator) != 0u, some && IsDefined(instigator as ScriptedPuppet) && TandemOwn.Entity(game, instigator.GetEntityID()), collision, collision && IsDefined(system) && TandemWheelsSync.CollisionOurs(game, system, vehicle), TandemDevices.IsDeviceHit(hitEvent));
  }

  // The device a hit came from (its source, else its instigator; null:
  // none).
  public static func DeviceOf(hitEvent: ref<gameHitEvent>) -> ref<Device> {
    let device = hitEvent.attackData.GetSource() as Device;
    return IsDefined(device) ? device : hitEvent.attackData.GetInstigator() as Device;
  }

  // A hit every game plays on its own copy of what dealt it: a device's
  // (its blast, a trap: set off on every copy, each hurting its own
  // game's NPCs; Devices.reds), but a turret's own shot (the host's turret
  // fires, its copies draw it: devices.md, "A device's fire"); a device's
  // effect ticking on it (the owner's copy of the effect ticks there).
  // A vehicle's explosion too: every game blows up its own copy of a
  // wreck (Traffic.reds Show, Wheels.reds Apply), each hurting its own
  // game's NPCs (TandemWheelsSync.CausedElsewhere keeps it).
  public static func EveryCopy(hitEvent: ref<gameHitEvent>) -> Bool {
    if TandemCombat.IsVehicleExplosion(hitEvent) {
      return true;
    }
    let device = TandemCombat.DeviceOf(hitEvent);
    return IsDefined(device) && (!IsDefined(device as SecurityTurret) || AttackData.IsDoT(hitEvent.attackData));
  }

  // A vehicle's own explosion (VehicleComponent.ExplodeVehicle, final-2.51.reds
  // 63529: its blast, Attacks.CarMediumKill, the vehicle its source).
  public static func IsVehicleExplosion(hitEvent: ref<gameHitEvent>) -> Bool {
    if !IsDefined(hitEvent.attackData.GetSource() as VehicleObject) {
      return false;
    }
    let definition = hitEvent.attackData.GetAttackDefinition();
    let record: wref<Attack_Record> = null;
    if IsDefined(definition) {
      record = definition.GetRecord();
    }
    return IsDefined(record) && record.GetID() == t"Attacks.CarMediumKill";
  }

  // What a hit on a proxy sends its owner (combat::ReportOf): 0 nothing, 1
  // our V's strike, 2 our NPC's, 3 our device's, 4 our vehicle's. Vanilla
  // drops a hit on a friend of its instigator (its quick exit, final.reds
  // (2.51):177153) unless it may shoot through friends (a vehicle's
  // collision always may: FriendlyFire); asked again here, as the rule
  // says.
  public static func ReportOf(game: GameInstance, hitEvent: ref<gameHitEvent>, damage: Float, instantKill: Bool) -> Int32 {
    let striker = TandemCombat.StrikerOf(game, hitEvent);
    let instigator = hitEvent.attackData.GetInstigator();
    let other = striker >= 2 && IsDefined(instigator);
    let friendly = other && Equals(GameObject.GetAttitudeBetween(hitEvent.target, instigator), EAIAttitude.AIA_Friendly);
    let throughFriends = other && (hitEvent.attackData.HasFlag(hitFlag.FriendlyFire) || StatusEffectSystem.ObjectHasStatusEffect(instigator, t"BaseStatusEffect.DoNotBlockShootingOnFriendlyFire"));
    return IsDefined(TandemOutcomes.Of(game)) ? TandemCombatRules.ReportOf(striker, friendly, throughFriends, damage, instantKill, TandemCombat.EveryCopy(hitEvent)) : 0;
  }

  // Another striker of ours than our V (report 2 an NPC, 3 a device, 4 a
  // vehicle): its attacker (the NPC, the vehicle's driver) and its source
  // (the device's entity, the vehicle's TrafficId), as the strike or the
  // effect names it.
  public static func AttackerOf(game: GameInstance, report: Int32, instigator: wref<GameObject>, vehicle: wref<VehicleObject>) -> Uint32 {
    let system = TandemCombat.System(game);
    if !IsDefined(system) {
      return 0u;
    }
    if report == 2 && IsDefined(instigator) {
      return system.SharedNpcOf(instigator.GetEntityID());
    }
    let driver: wref<GameObject> = null;
    if report == 4 && IsDefined(vehicle) {
      driver = VehicleComponent.GetDriverMounted(game, vehicle.GetEntityID());
    }
    return IsDefined(driver) ? system.SharedNpcOf(driver.GetEntityID()) : 0u;
  }

  public static func SourceOf(game: GameInstance, report: Int32, device: wref<Device>, vehicle: wref<VehicleObject>) -> Uint64 {
    if report == 3 && IsDefined(device) {
      let id = device.GetEntityID();
      return EntityID.ToHash(id);
    }
    let traffic = TandemTraffic.Of(game);
    return report == 4 && IsDefined(vehicle) && IsDefined(traffic) ? Cast<Uint64>(traffic.IdOfBody(vehicle.GetEntityID())) : 0ul;
  }

  // Our NPC's, device's or vehicle's hit on another game's NPC (its proxy
  // here): to that NPC's owner, a strike naming who struck
  // (proto::kStrikeByNpc, kStrikeByDevice, kStrikeByVehicle), whose game
  // applies it from its own body of it (its proxy of our NPC, its copy of
  // the device or the car). No XP, no last blow of ours: no V of ours
  // struck.
  public static func NpcStrikes(game: GameInstance, npc: Uint32, hitEvent: ref<gameHitEvent>, damage: Float, flags: Int32, report: Int32) -> Void {
    let outcomes = TandemOutcomes.Of(game);
    let vehicle = hitEvent.attackData.GetSource() as VehicleObject;
    let attacker = TandemCombat.AttackerOf(game, report, hitEvent.attackData.GetInstigator(), vehicle);
    let source = TandemCombat.SourceOf(game, report, TandemCombat.DeviceOf(hitEvent), vehicle);
    outcomes.Measured(hitEvent, npc, damage, flags | TandemCombatRules.StrikerBy(report, attacker != 0u), attacker, source);
    TandemNative.LogDebug(s"combat: our \(report == 3 ? "device" : report == 4 ? "vehicle" : "npc") \(report == 2 ? attacker : Cast<Uint32>(source))'s hit on proxy \(npc) for \(damage), for its owner");
  }

  // Its owner's game deals this proxy's NPC no damage now (a boss between two
  // phases: its Invulnerable effect is worn here too, Bosses.reds): the
  // owner says it cannot die, and our copy is invulnerable. Not one only
  // immortal: that one loses health.
  public static func ImmuneNow(game: GameInstance, npc: Uint32, target: wref<GameObject>) -> Bool {
    let body = target as ScriptedPuppet;
    let system = TandemCombat.System(game);
    return IsDefined(body) && IsDefined(system) && IsDefined(system.Npcs()) && system.Npcs().SaidProtected(npc) && TandemOutcomes.Invulnerable(body);
  }

  // A hit on a proxy: what it would take, measured, not applied; sent to
  // the NPC's owner when it is our V's or our NPC's; the game's feedback
  // for it. One immune now (ImmuneNow): sent all the same, its owner judges
  // it, but no damage number, hit marker nor XP here, as vanilla gives none
  // (InvulnerabilityCheck: DealNoDamage, no damage event).
  public static func DealOnProxy(game: GameInstance, npc: Uint32, hitEvent: ref<gameHitEvent>) -> Void {
    let lost: array<SDamageDealt>;
    StatPoolsManager.ApplyDamage(hitEvent, false, lost);
    let measured = 0.0;
    for dealt in lost {
      if Equals(dealt.affectedStatPool, gamedataStatPoolType.Health) {
        measured += dealt.value;
      }
    }
    let instigator = hitEvent.attackData.GetInstigator();
    let outcomes = TandemOutcomes.Of(game);
    let ours = TandemCombat.StrikerOf(game, hitEvent) == 1 && IsDefined(outcomes);
    let immune = TandemCombat.ImmuneNow(game, npc, hitEvent.target);
    // What goes to the owner; the rest (XP, last blow, feedback) is what
    // this proxy took here.
    let damage = ours ? TandemCombat.ForOwnerToJudge(npc, hitEvent, measured) : measured;
    let report = TandemCombat.ReportOf(game, hitEvent, damage, false);
    if report >= 2 {
      TandemCombat.NpcStrikes(game, npc, hitEvent, damage, TandemOutcomes.StrikeFlags(hitEvent, damage, TandemCombat.Health(game, hitEvent.target)), report);
    }
    if report == 1 {
      // Sent when its pipeline ends, with the poise it took (Outcomes.reds).
      outcomes.Measured(hitEvent, npc, damage, TandemOutcomes.StrikeFlags(hitEvent, damage, TandemCombat.Health(game, hitEvent.target)), 0u, 0ul);
      if immune {
        TandemNative.LogDebug(s"combat: hit on proxy \(npc) for \(damage), for the host (invulnerable now: nothing shown, no XP)");
        return;
      }
      let xp = TandemCombat.AwardDamageExperience(game, hitEvent, measured);
      TandemAssists.Hurt(hitEvent.target as NPCPuppet, xp);
      TandemNative.LogDebug(s"combat: hit on proxy \(npc) for \(damage), for the host (skill XP for \(xp)% of its health queued)");
      // It takes the last of the health this proxy has here: a kill, or a
      // knock-out for a non-lethal one on an NPC that can be defeated
      // (combat::LastBlowOf), if its owner's game, which applies the damage
      // to its own health, agrees. The proxy stands until it says so
      // (Npcs.reds LastOfHealth).
      let health = TandemCombat.Health(game, hitEvent.target);
      let body = hitEvent.target as NPCPuppet;
      let blow = TandemCombatRules.LastBlow(measured, health, hitEvent.attackData.HasFlag(hitFlag.Nonlethal), IsDefined(body) && body.IsDefeatMechanicActive());
      if blow != 0 {
        TandemCombat.System(game).LastOfHealth(npc, measured, health, blow == 2);
      }
    }
    if immune {
      return;
    }
    // The feedback the game gives for a hit (damage numbers, hit marker),
    // as SendDamageEvents would.
    let dealtEvent = new gameTargetDamageEvent();
    dealtEvent.target = hitEvent.target;
    dealtEvent.attackData = hitEvent.attackData;
    dealtEvent.hitPosition = hitEvent.hitPosition;
    dealtEvent.hitDirection = hitEvent.hitDirection;
    dealtEvent.hitRepresentationResult = hitEvent.hitRepresentationResult;
    dealtEvent.damage = measured;
    if IsDefined(instigator) {
      instigator.QueueEvent(dealtEvent);
    }
  }

  // Host: an instant kill of a guest's puppet is that player's game's (sent
  // to it, no damage here).
  public static func InstantKillOnPuppet(hitEvent: ref<gameHitEvent>) -> Void {
    hitEvent.attackData.AddFlag(hitFlag.DealNoDamage, n"tandem_puppet");
    hitEvent.attackData.AddFlag(hitFlag.DontShowDamageFloater, n"tandem_puppet");
  }

  // Guest: an instant kill of a proxy is its owner's (no damage here; our
  // V's is sent, and the proxy dies when its owner says so).
  public static func InstantKillOnProxy(game: GameInstance, npc: Uint32, hitEvent: ref<gameHitEvent>) -> Void {
    hitEvent.attackData.AddFlag(hitFlag.DealNoDamage, n"tandem_proxy");
    hitEvent.attackData.AddFlag(hitFlag.DontShowDamageFloater, n"tandem_proxy");
    let outcomes = TandemOutcomes.Of(game);
    let report = TandemCombat.ReportOf(game, hitEvent, 0.0, true);
    if report == 1 {
      outcomes.Measured(hitEvent, npc, 0.0, TandemOutcomes.StrikeFlags(hitEvent, 0.0, 0.0) | 8, 0u, 0ul);
      TandemNative.Log(s"combat: instant kill on proxy \(npc), for the host");
      TandemCombat.System(game).LastOfHealth(npc, 0.0, TandemCombat.Health(game, hitEvent.target), false);
    } else if report >= 2 {
      TandemCombat.NpcStrikes(game, npc, hitEvent, 0.0, TandemOutcomes.StrikeFlags(hitEvent, 0.0, 0.0) | 8, report);
    }
  }

  // A status effect applied (not on spawn) that may go to the NPC's owner:
  // not a guest's own XP marker, not a breach's daemon (the NPC's owner runs
  // those from the breach itself, Breach.reds); one put on again only as
  // AgainDue says.
  public static func ForwardsEffect(npcBody: ref<NPCPuppet>, evt: ref<ApplyStatusEffectEvent>) -> Bool {
    if evt.isAppliedOnSpawn || !IsDefined(evt.staticData) || TandemCombat.IsOwnMarker(evt.staticData.GetID()) || TandemBreach.IsDaemonEffect(evt.staticData.GetID()) {
      return false;
    }
    return TandemCombat.AgainDue(npcBody, evt);
  }

  // One put on a proxy that wears it already (a second EMP or flash grenade,
  // a stun on one a partner stunned) starts its time again, on its owner's
  // NPC too: unsaid, that one was over it at the first one's end. Only what
  // changes how the NPC behaves (its AIData), twice a second at most (a
  // burst's every bullet).
  // job thread safe: it writes the event's own body's two fields
  private static func AgainDue(npcBody: ref<NPCPuppet>, evt: ref<ApplyStatusEffectEvent>) -> Bool {
    let effect = evt.staticData.GetID();
    let now = EngineTime.ToFloat(GameInstance.GetEngineTime(npcBody.GetGame()));
    let lately = effect == npcBody.tandemEffectSaid && now - npcBody.tandemEffectSaidAt < 0.5;
    if !evt.isNewApplication && (lately || !IsDefined(evt.staticData.AIData())) {
      return false;
    }
    npcBody.tandemEffectSaid = effect;
    npcBody.tandemEffectSaidAt = now;
    return true;
  }

  // Our V's status effect on a proxy: to its owner. The Relic's arm attacks
  // mark their target with no instigator (Outcomes.reds IsRelicMark): ours
  // all the same, and on a proxy our hit has killed already too (the marks
  // act on the dead).
  //
  // Our NPC's, device's or vehicle's on a proxy (its grenade's burning, a
  // turret's shock): to its owner the same way, naming who put it (as a
  // strike names its striker), whose game puts it on its NPC from its own
  // body of that striker (combat::ForwardsEffectOf: not a device's every
  // game plays on its own copy).
  public static func ForwardEffect(npcBody: ref<NPCPuppet>, evt: ref<ApplyStatusEffectEvent>) -> Void {
    let game = npcBody.GetGame();
    let player = GetPlayer(game);
    let relic = TandemOutcomes.IsRelicMark(evt.staticData.GetID()) && TandemOwn.IsProxy(game, npcBody.GetEntityID());
    let ours = IsDefined(player) && (evt.instigatorEntityID == player.GetEntityID() || relic);
    let npc = relic ? TandemOutcomes.ProxyEvenDead(game, npcBody) : TandemCombat.ProxyNpc(game, npcBody);
    if npc == 0u {
      return;
    }
    let from = ours ? null : GameInstance.FindEntityByID(game, evt.instigatorEntityID) as GameObject;
    let device = from as Device;
    let vehicle = from as VehicleObject;
    let report = TandemCombatRules.ForwardsEffectOf(TandemCombat.EffectStriker(game, ours, from), IsDefined(device) && !IsDefined(device as SecurityTurret));
    if report == 0 {
      return;
    }
    let attacker = TandemCombat.AttackerOf(game, report, from, vehicle);
    let ids: array<TweakDBID>;
    ArrayPush(ids, evt.staticData.GetID());
    TandemNative.SendNpcEffect(npc, ids, TandemCombatRules.StrikerBy(report, attacker != 0u), attacker, TandemCombat.SourceOf(game, report, device, vehicle));
    TandemNative.LogDebug(s"combat: status effect \(TandemNames.Of(evt.staticData.GetID())) on proxy \(npc) sent to its owner\(report == 1 ? "" : s" (put by our \(report == 2 ? "npc" : report == 3 ? "device" : "vehicle"))")");
  }

  // Who put an effect on a proxy (combat::StrikerOf): our V (`ours`), an
  // NPC our game runs, a device, a vehicle whose collisions are ours, or
  // anyone else (`from`, its instigator: null none).
  public static func EffectStriker(game: GameInstance, ours: Bool, from: ref<GameObject>) -> Int32 {
    let some = IsDefined(from);
    let vehicle = from as VehicleObject;
    let system = TandemCombat.System(game);
    return TandemCombatRules.StrikerOf(ours || some, ours, false, some && IsDefined(from as ScriptedPuppet) && TandemOwn.Entity(game, from.GetEntityID()), IsDefined(vehicle), IsDefined(vehicle) && IsDefined(system) && TandemWheelsSync.CollisionOurs(game, system, vehicle), IsDefined(from as Device));
  }

  // ProcessPipeline: hits whose outcome another game decides, left alone
  // before ours runs (true). Host: a shot at a guest's puppet that the
  // guest's game fires and decides (Shots.reds): never a second hit from
  // here. Any game: a bullet drawn here for someone else's shot
  // (Presence.reds): its shooter's game decided what it hit. Else our V's
  // bullet that hit this after a ricochet: the others draw its bounce.
  // Nor is one of ours out of our V's way hurt (TandemVisibility.Absent): a
  // blast's hit; a shot finds none of its shapes.
  public static func DecidedElsewhere(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Bool {
    if IsDefined(hitEvent.target) && TandemVisibility.TakesNoHit(hitEvent) {
      return true;
    }
    let shots = TandemShots.Of(game);
    if IsDefined(shots) && shots.SimulatedByGuest(hitEvent) {
      return true;
    }
    let presence = TandemPresenceSync.Of(game);
    if IsDefined(presence) && presence.Cosmetic(hitEvent) {
      return true;
    }
    TandemPresenceSync.OurRicochet(game, hitEvent);
    return false;
  }

  // ProcessPipeline: a duel is its starter's (a hit on a fist fight's
  // opponent from a V that is not in it is dropped: Contests.reds); what
  // another V's game computed already (its effects' ticks and explosions,
  // its thrown objects' copies, a guest's car copy's collisions) arrives as
  // strikes or AreaHit (true: dropped).
  public static func NotOurs(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Bool {
    if TandemContests.Watched(game, hitEvent) {
      return true;
    }
    if TandemOutcomes.IsRemoteComputed(game, hitEvent) {
      TandemNative.LogDebug(s"combat: another V's own hit on \(EntityID.ToDebugStringDecimal(hitEvent.target.GetEntityID())) left to their game (type \(EnumInt(hitEvent.attackData.GetAttackType())))");
      return true;
    }
    return false;
  }

  // ProcessPipeline: a hit on a remote player's puppet. Its reaction is our
  // game's own, now: not shown again when that V's game tells the hit
  // (HitsTaken.reds).
  public static func EntersOnPuppet(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Void {
    let victim = TandemCombat.PuppetPlayer(game, hitEvent.target);
    if victim != 0u {
      TandemNative.LogDebug(s"combat: a hit on player \(victim)'s puppet enters the pipeline (type \(EnumInt(hitEvent.attackData.GetAttackType())))");
      TandemHitsTaken.Native(game, victim, hitEvent);
    }
  }

  // Who set a hit's flag (its source: "no_valid_damage", "invulnerable",
  // "FriendlyFireIgnored"...), "none" when unset: npcs-blast-guest's
  // grenades on a guest came with the no-damage flag, its reason unread
  // (2026-11-29).
  public static func FlagSource(data: ref<AttackData>, flag: hitFlag) -> String {
    let flags = data.GetFlags();
    for f in flags {
      if Equals(f.flag, flag) {
        return NameToString(f.source);
      }
    }
    return "none";
  }

  // ProcessPipeline: the end of a forwarded hit on our V (one that never
  // reached DealDamages: dodged, evaded, blocked, immune, said).
  public static func EndForwarded(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Void {
    let system = TandemCombat.System(game);
    if IsDefined(system) && system.IsForwardedHit(hitEvent) {
      if !hitEvent.attackData.HasFlag(hitFlag.SuccessfulAttack) {
        TandemNative.LogDebug(s"combat: npc hit on our V dealt no damage (no-damage flag \(hitEvent.attackData.HasFlag(hitFlag.DealNoDamage)) by \(TandemCombat.FlagSource(hitEvent.attackData, hitFlag.DealNoDamage)), evaded \(hitEvent.attackData.HasFlag(hitFlag.WasEvaded)), blocked \(hitEvent.attackData.WasBlocked()), deflected \(hitEvent.attackData.WasDeflectedAny()); its attack position \(Vector4.Distance(hitEvent.attackData.GetAttackPosition(), hitEvent.target.GetWorldPosition())) m from our V)");
      }
      system.ForgetForwardedHit(hitEvent);
    }
  }

  // An NPC's hit with no weapon on our V: our game skips its one-shot cap
  // for it (ProcessOneShotProtection), applied by CapForwarded (0: none;
  // a partner's, by the shot: PartnerFire.reds).
  private static func OneShotOf(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Float {
    let instigator = hitEvent.attackData.GetInstigator();
    let oneShot = !IsDefined(hitEvent.attackData.GetWeapon()) && hitEvent.target.IsPlayer() && TandemCombat.PuppetPlayer(game, instigator) == 0u;
    return oneShot ? TandemCombat.OneShotCap(game, hitEvent.target) : 0.0;
  }

  // The most one NPC hit may take from our V at the session's difficulty
  // (ProcessOneShotProtection): a share of its maximum health.
  public static func OneShotCap(game: GameInstance, target: ref<GameObject>) -> Float {
    let share = 0.0;
    switch GameInstance.GetStatsDataSystem(game).GetDifficulty() {
      case gameDifficulty.Story:
        share = TweakDBInterface.GetFloat(t"Constants.DamageSystem.maxPercentDamagePerHitStory", 0.0);
        break;
      case gameDifficulty.Easy:
        share = TweakDBInterface.GetFloat(t"Constants.DamageSystem.maxPercentDamagePerHitEasy", 0.0);
        break;
      case gameDifficulty.Hard:
        share = TweakDBInterface.GetFloat(t"Constants.DamageSystem.maxPercentDamagePerHitHard", 0.0);
        break;
      case gameDifficulty.VeryHard:
        share = TweakDBInterface.GetFloat(t"Constants.DamageSystem.maxPercentDamagePerHitVeryHard", 0.0);
        break;
    }
    let maxHealth = GameInstance.GetStatsSystem(game).GetStatValue(Cast<StatsObjectID>(target.GetEntityID()), gamedataStatType.Health);
    return maxHealth * share / 100.0;
  }

  public static func Health(game: GameInstance, target: wref<GameObject>) -> Float {
    return GameInstance.GetStatPoolsSystem(game).GetStatPoolValue(Cast<StatsObjectID>(target.GetEntityID()), gamedataStatPoolType.Health, false);
  }

  // ---- guest: our hits on a proxy ----

  // The skill XP of a hit on a proxy, queued as StatPoolsManager.DrainStatPool
  // does when damage is applied for real (final.reds 219283-219327): the
  // share of the target's health pool this hit drains, in percent. The proxy's
  // pool mirrors the host's NPC (Npcs.reds ApplyHealth). The queue is paid
  // when the proxy dies (Npcs.reds Die).
  public static func AwardDamageExperience(game: GameInstance, hitEvent: ref<gameHitEvent>, damage: Float) -> Float {
    let drained = TandemCombat.ShareTaken(game, hitEvent.target, damage);
    if drained > 0.0 {
      RPGManager.AwardExperienceFromDamage(hitEvent, drained);
    }
    return drained;
  }

  // The share of its health a hit of ours of `damage` takes, in percent, and
  // counts off it.
  // job thread safe: it writes two scalars of the hit's own target
  public static func ShareTaken(game: GameInstance, victim: ref<GameObject>, damage: Float) -> Float {
    let pools = GameInstance.GetStatPoolsSystem(game);
    let id = Cast<StatsObjectID>(victim.GetEntityID());
    let percent = pools.GetStatPoolValue(id, gamedataStatPoolType.Health, true);
    let points = pools.ToPoints(id, gamedataStatPoolType.Health, percent);
    if points <= 0.0 {
      points = 1.0;
    }
    // The proxy's pool is lowered only by its owner's word (one of ours a
    // little after the hit): every hit before it was measured against the
    // same health, and together they queued more than 100 % (a shotgun's
    // pellets, a burst). What our hits took since that word is kept on the
    // hit's target and counted off.
    let target = victim as NPCPuppet;
    let left = percent;
    if IsDefined(target) {
      if target.tandemXpBase != percent {
        target.tandemXpBase = percent;
        target.tandemXpTaken = 0.0;
      }
      left = MaxF(percent - target.tandemXpTaken, 0.0);
    }
    let drained = MinF(damage * percent / points, left);
    if drained > 0.0 && IsDefined(target) {
      target.tandemXpTaken += drained;
    }
    return drained;
  }
}

// A proxy's health as our skill XP last measured it, and what our hits took
// of it since (TandemCombat.AwardDamageExperience).
@addField(NPCPuppet)
public let tandemXpBase: Float;

@addField(NPCPuppet)
public let tandemXpTaken: Float;

// The last status effect put on this body here that its owner may be told of
// (TandemCombat.AgainDue), and when (engine time).
@addField(NPCPuppet)
public let tandemEffectSaid: TweakDBID;

@addField(NPCPuppet)
public let tandemEffectSaidAt: Float;

// A boss's weak spots (WeakspotObject: a plate, a heat sink, a mech's
// vents), each an entity of its own on its NPC. Our fire on a proxy's
// breaks the proxy's on our screen as alone; the share of its health each
// hit took goes to the NPC's owner (WeakSpotHit), whose real weak spot
// takes the same: its destruction there sets its fact and moves the boss
// on (ScriptedWeakspotObject.OnWeakspotDestroy, final.reds:293345), on the
// game that runs the quest's NPC.
public abstract class TandemWeakSpots {
  // Its health, percent.
  public static func Health(game: GameInstance, spot: ref<GameObject>) -> Float {
    return GameInstance.GetStatPoolsSystem(game).GetStatPoolValue(Cast<StatsObjectID>(spot.GetEntityID()), gamedataStatPoolType.WeakspotHealth, true);
  }

  // Its NPC's weak spots, in the component's order.
  public static func Of(npc: ref<ScriptedPuppet>) -> array<wref<WeakspotObject>> {
    let spots: array<wref<WeakspotObject>>;
    let component = IsDefined(npc) ? npc.GetWeakspotComponent() : null;
    if IsDefined(component) {
      component.GetWeakspots(spots);
    }
    return spots;
  }

  // What a hit on a weak spot takes, in percent of its health, measured as
  // DealDamages would apply it (StatPoolsManager.ApplyDamage, not for real;
  // DrainStatPool's points to percent, final.reds 219136-219145). Its
  // health is the WeakspotHealth pool, which a hit drains through its hit
  // shape's pool (ApplyLocalizedDamageSingle, final.reds:218995); the
  // Health pool stands in only when nothing of that one was taken (a spot
  // has none: a hit without shapes measured 0, npcs-weakspot 2026-11-21).
  public static func Measure(game: GameInstance, hitEvent: ref<gameHitEvent>, spot: ref<WeakspotObject>) -> Float {
    let lost: array<SDamageDealt>;
    StatPoolsManager.ApplyDamage(hitEvent, false, lost);
    let points = 0.0;
    let whole = 0.0;
    for dealt in lost {
      if Equals(dealt.affectedStatPool, gamedataStatPoolType.WeakspotHealth) {
        points += dealt.value;
      } else if Equals(dealt.affectedStatPool, gamedataStatPoolType.Health) {
        whole += dealt.value;
      }
    }
    let pools = GameInstance.GetStatPoolsSystem(game);
    let id = Cast<StatsObjectID>(spot.GetEntityID());
    if points > 0.0 {
      return pools.ToPercentage(id, gamedataStatPoolType.WeakspotHealth, points);
    }
    return whole > 0.0 ? pools.ToPercentage(id, gamedataStatPoolType.Health, whole) : 0.0;
  }

  // (npcs-weakspot) What a hit that took nothing measured was made of: its
  // hit shapes, those that name a pool, and each pool it would drain.
  public static func Describe(hitEvent: ref<gameHitEvent>) -> String {
    let shapes = hitEvent.hitRepresentationResult.hitShapes;
    let named = 0;
    for shape in shapes {
      let data = shape.userData as HitData_Base;
      named += IsDefined(data) && NotEquals(data.m_bodyPartStatPoolName, n"None") ? 1 : 0;
    }
    let lost: array<SDamageDealt>;
    StatPoolsManager.ApplyDamage(hitEvent, false, lost);
    let pools = "";
    for dealt in lost {
      pools += s" \(ToString(dealt.affectedStatPool)) \(dealt.value)";
    }
    return s"\(ArraySize(shapes)) hit shapes, \(named) naming a pool; would drain:\(Equals(pools, "") ? " nothing" : pools)";
  }

  // Guest: our V's fire on a weak spot of proxy `npc` ran (DealDamages):
  // what it lost (`had` before, `measured` what it would take), to the NPC's
  // owner.
  public static func Hit(game: GameInstance, hitEvent: ref<gameHitEvent>, spot: ref<WeakspotObject>, npc: Uint32, had: Float, measured: Float) -> Void {
    let drain = had - TandemWeakSpots.Health(game, spot);
    let share = drain > 0.0 ? drain : MinF(measured, had);
    if share <= 0.0 {
      TandemNative.LogDebug(s"combat: a hit on a weak spot of proxy \(npc) took nothing (\(had)% whole): \(TandemWeakSpots.Describe(hitEvent))");
    }
    TandemWeakSpots.Lost(spot, npc, share);
  }

  // Guest: our hit on a proxy's weak spot took `drain` percent of it.
  public static func Lost(spot: ref<WeakspotObject>, npc: Uint32, drain: Float) -> Void {
    let record = spot.GetRecord();
    let spots = TandemWeakSpots.Of(spot.GetOwner() as ScriptedPuppet);
    let index = -1;
    let i = 0;
    while i < ArraySize(spots) {
      if IsDefined(spots[i]) && spots[i].GetEntityID() == spot.GetEntityID() {
        index = i;
      }
      i += 1;
    }
    if drain <= 0.0 || index < 0 || !IsDefined(record) {
      // (npcs-weakspot) why a hit on a proxy's weak spot went nowhere.
      TandemNative.LogDebug(s"combat: our hit on weak spot \(index) of proxy \(npc) took nothing measured (\(drain)%, record \(IsDefined(record)))");
      return;
    }
    TandemFight.SendWeakSpot(npc, record.GetID(), index, drain);
    TandemNative.LogDebug(s"combat: our hit took \(drain)% of weak spot \(index) (\(TandemNames.Of(record.GetID()))) of proxy \(npc), for its owner");
  }

  // The NPC's owner: another V's fire on a weak spot of one of our NPCs (its
  // proxy there): the same share off ours, from that V's puppet. The one at
  // its index if it is of that record, else the first of that record still
  // whole.
  public static func Take(game: GameInstance, event: TandemFightEvent, npcs: ref<TandemNpcs>) -> Void {
    let body = npcs.Owns(event.npc) ? GameInstance.FindEntityByID(game, npcs.EntityOfNpc(event.npc)) as ScriptedPuppet : null;
    if !IsDefined(body) || body.IsDead() {
      return;
    }
    let index = event.level;
    let pick = TandemWeakSpots.Pick(body, index, event.attack);
    let what = TandemNames.Of(event.attack);
    if !IsDefined(pick) || pick.IsDead() || pick.IsInvulnerable() {
      TandemNative.Log(s"combat: player \(event.player)'s hit on weak spot \(index) (\(what)) of npc \(event.npc) dropped (none whole and open here)");
      return;
    }
    let by = TandemNpcs.PuppetOf(game, event.player);
    GameInstance.GetStatPoolsSystem(game).RequestChangingStatPoolValue(Cast<StatsObjectID>(pick.GetEntityID()), gamedataStatPoolType.WeakspotHealth, -event.damage, by, false, true);
    npcs.Bosses().SpotTaken(event.npc, event.player);
    TandemNative.Log(s"combat: player \(event.player)'s hit took \(event.damage)% of weak spot \(index) (\(what)) of npc \(event.npc): \(TandemWeakSpots.Health(game, pick))% left");
  }

  // Which of its weak spots (combat::PickSpot), null: none.
  private static func Pick(body: ref<ScriptedPuppet>, index: Int32, attack: TweakDBID) -> wref<WeakspotObject> {
    let spots = TandemWeakSpots.Of(body);
    let matches: array<Bool>;
    let dead: array<Bool>;
    for candidate in spots {
      ArrayPush(matches, IsDefined(candidate) && IsDefined(candidate.GetRecord()) && candidate.GetRecord().GetID() == attack);
      ArrayPush(dead, IsDefined(candidate) && candidate.IsDead());
    }
    let at = TandemCombatRules.PickSpot(index, matches, dead);
    let pick: wref<WeakspotObject>;
    if at >= 0 {
      pick = spots[at];
    }
    return pick;
  }

  // (test) Our V 3 m behind (or before) the proxy, facing it; and where its
  // weak spots stand out of its body, for a shot that hit the body instead.
  public static func Stand(game: GameInstance, player: ref<PlayerPuppet>, proxy: ref<ScriptedPuppet>, behind: Bool) -> Void {
    if !IsDefined(player) || !IsDefined(proxy) {
      TandemNative.Log("npc weakspot: no proxy to stand by");
      return;
    }
    let at = proxy.GetWorldPosition();
    let ahead = proxy.GetWorldForward();
    let right = proxy.GetWorldRight();
    let to = at + ahead * (behind ? -3.0 : 3.0);
    to.W = 1.0;
    GameInstance.GetTeleportationFacility(game).Teleport(player, to, Vector4.ToRotation(at - to));
    let where = "";
    for spot in TandemWeakSpots.Of(proxy) {
      if IsDefined(spot) {
        let off = spot.GetWorldPosition() - at;
        where += s" \(FloatToStringPrec(Vector4.Dot(off, ahead), 2)) ahead \(FloatToStringPrec(Vector4.Dot(off, right), 2)) right \(FloatToStringPrec(off.Z, 2)) up,";
      }
    }
    TandemNative.Log(s"npc weakspot: our V 3 m \(behind ? "behind" : "before") \(EntityID.ToDebugStringDecimal(proxy.GetEntityID())), its spots:\(where)");
  }

  // (test) tools/game.sh cmd "npc weakspot [N]": our V's hit of N (default
  // 40) on the first whole weak spot of the nearest proxy that takes hits
  // (a boss's plate shut in its phase does not: IsInvulnerable). A built
  // hit has no hit shapes, and took nothing of a spot (2026-11-21):
  // "npc weakspot draw" (our V draws its last weapon), then "npc weakspot
  // shot" (a real bullet of the gun in V's hands at each open spot, as
  // the game fires one at a place: its hit is the game's own).
  // "npc weakspot behind" (or "front") first: our V 3 m off on that side.
  // The spots stand out of one side of the body (the Sasquatch's tank, her
  // back): from the other the same bullet stops in the body, a plain hit
  // (q113's Smasher shot from 23 m, 2026-12-24: his abdomen).
  public static func Test(game: GameInstance, proxy: ref<ScriptedPuppet>, amount: Float, how: String) -> Void {
    let player = GetPlayer(game);
    if Equals(how, "behind") || Equals(how, "front") {
      TandemWeakSpots.Stand(game, player, proxy, Equals(how, "behind"));
      return;
    }
    let target: wref<WeakspotObject>;
    let open: array<wref<WeakspotObject>>;
    let shut = 0;
    for candidate in TandemWeakSpots.Of(proxy) {
      if IsDefined(candidate) && !candidate.IsDead() {
        if candidate.IsInvulnerable() {
          shut += 1;
        } else {
          ArrayPush(open, candidate);
          if !IsDefined(target) {
            target = candidate;
          }
        }
      }
    }
    if IsDefined(player) && Equals(how, "draw") {
      let held = GameObject.GetActiveWeapon(player);
      if IsDefined(held) && !held.IsMelee() {
        TandemNative.Log(s"npc weakspot: our V holds \(TandemNames.Of(ItemID.GetTDBID(held.GetItemID())))");
        return;
      }
      // A gun, whatever the save holds: its last or first ranged weapon,
      // else the game's stand-in pistol, as a forced combat in a vehicle
      // draws it (EnteringCombatEvents, final.reds:549571-549597). The last
      // weapon of any kind was a blade or none (npcs-weakspot, 2026-11-21:
      // "no gun in our V's hands" 5 s after the draw).
      let equipment = GameInstance.GetScriptableSystemsContainer(game).Get(n"EquipmentSystem") as EquipmentSystem;
      let data = EquipmentSystem.GetData(player);
      let own = IsDefined(data) ? data.GetLastUsedOrFirstAvailableRangedWeapon() : ItemID.None();
      if ItemID.IsValid(own) {
        let request = new EquipmentSystemWeaponManipulationRequest();
        request.owner = player;
        request.requestType = EquipmentManipulationAction.RequestLastUsedOrFirstAvailableRangedWeapon;
        equipment.QueueRequest(request);
      } else {
        let draw = new DrawItemRequest();
        draw.owner = player;
        draw.itemID = ItemID.CreateQuery(t"Items.Preset_V_Unity_Cutscene");
        equipment.QueueRequest(draw);
      }
      TandemNative.Log(s"npc weakspot: our V draws its weapon (\(ItemID.IsValid(own) ? TandemNames.Of(ItemID.GetTDBID(own)) : "the stand-in pistol"); held before: \(IsDefined(held) ? TandemNames.Of(ItemID.GetTDBID(held.GetItemID())) : "nothing"))");
      return;
    }
    if !IsDefined(player) || !IsDefined(target) {
      TandemNative.Log(s"npc weakspot: none open on the nearest proxy (\(shut) shut)");
      return;
    }
    if Equals(how, "shot") {
      let gun = GameObject.GetActiveWeapon(player);
      if !IsDefined(gun) || !gun.IsAttached() || gun.IsMelee() {
        TandemNative.Log(s"npc weakspot: no gun in our V's hands (npc weakspot draw): \(!IsDefined(gun) ? "nothing held" : (gun.IsMelee() ? "a melee weapon, " : "not attached yet, ") + TandemNames.Of(ItemID.GetTDBID(gun.GetItemID())))");
        return;
      }
      for spot in open {
        let at = spot.GetWorldPosition();
        let params: gameprojectileWeaponParams;
        // A native struct local is not cleared by the script VM: every
        // field the shot reads is set (as Presence.reds, Bullet).
        params.targetPosition = at;
        params.smartGunSpreadOnHitPlane = Vector3(0.0, 0.0, 0.0);
        params.charge = 0.0;
        params.smartGunAccuracy = 0.0;
        params.smartGunIsProjectileGuided = false;
        params.hitPlaneOffset = Vector4(0.0, 0.0, 0.0, 0.0);
        params.shootingOffset = 0.0;
        params.ignoreWeaponOwnerCollision = true;
        params.range = 0.0;
        params.ignoreMountedVehicleCollision = true;
        let place: WorldPosition; // assigned on every path: filled whole by WorldPosition.SetVector4 at once
        WorldPosition.SetVector4(place, at);
        AIWeapon.SetAttackBasedOnTimeDilation(player, gun);
        gun.AI_ShootAt(IPositionProvider.CreateStaticPositionProvider(place), spot, player, Cast<Uint16>(0), params, Cast<Uint8>(1), 0.0, 0.01);
      }
      TandemNative.Log(s"npc weakspot: a shot of \(TandemNames.Of(ItemID.GetTDBID(gun.GetItemID()))) at each of \(ArraySize(open)) open weak spots of \(EntityID.ToDebugStringDecimal(proxy.GetEntityID())) (\(shut) shut), the first \(TandemWeakSpots.Health(game, target))% whole, \(Vector4.Distance(player.GetWorldPosition(), target.GetWorldPosition())) m off");
      return;
    }
    let context: AttackInitContext;
    context.record = TweakDBInterface.GetAttackRecord(t"Attacks.VehicleImpact");
    context.instigator = player;
    context.source = player;
    let hit = new gameHitEvent();
    hit.attackData = new AttackData();
    hit.target = target;
    hit.attackComputed = new gameAttackComputed();
    hit.attackComputed.SetAttackValue(amount, gamedataDamageType.Physical);
    hit.attackData.SetSource(player);
    hit.attackData.SetInstigator(player);
    hit.attackData.SetAttackDefinition(IAttack.Create(context));
    // A shot's hit on the spot gets this flag from the spot itself
    // (WeakspotObject.ProcessDamagePipeline, final.reds:293612), which a
    // queued hit skips; set here as a shot would have it (the hit took no
    // measured share without it, unproven why: npcs-weakspot).
    hit.attackData.AddFlag(hitFlag.WeakspotHit, n"tandem_test");
    GameInstance.GetDamageSystem(game).QueueHitEvent(hit, target);
    TandemNative.Log(s"npc weakspot: \(EntityID.ToDebugStringDecimal(target.GetEntityID())) of \(EntityID.ToDebugStringDecimal(proxy.GetEntityID())), \(TandemWeakSpots.Health(game, target))% whole");
  }
}

// Guest: a proxy's own hit on our V plays no hit reaction there (a shake,
// a rumble, a camera or a remote-controlled car let go) but our V's own
// block or parry of it, nor its status effects (Outcomes.reds PostProcess):
// the owner's hit, when it sends one, plays them (combat::RunsProxyHitStage).
@wrapMethod(DamageSystem)
private final func ProcessHitReaction(hitEvent: ref<gameHitEvent>) {
  let game = GetGameInstance();
  if TandemOutcomes.IsProxyComputed(game, hitEvent) && !TandemCombat.RunsProxyStage(game, hitEvent, 1) {
    return;
  }
  wrappedMethod(hitEvent);
}

// A proxy's weak spot broken here (our fire, or its owner's word: Bosses.reds
// Spots) breaks the game's way, its look and its collider, but its fact and
// its blast are the owner's: its owner's real one sets the fact on the game
// that runs the quest's NPC and fires the attack there. Here the fact landed
// on our own game, and the blast (instigated by our V, DestroyWeakspot's
// local player) hit the boss's proxy and its neighbours as our strikes, on
// top of the owner's own (pass 5). Only the spot's own fields change.
@addMethod(ScriptedWeakspotObject)
public func TandemDisarmOnProxy() -> Void {
  let owner = this.GetOwner();
  if IsDefined(owner) && TandemOwn.IsProxy(this.GetGame(), owner.GetEntityID()) {
    this.m_weakspotOnDestroyProperties.m_addFact = n"None";
    this.m_weakspotOnDestroyProperties.m_attackRecordID = TDBID.None();
  }
}

// job thread safe: it reads the session's proxies and writes only the spot's own fields
@wrapMethod(ScriptedWeakspotObject)
protected cb func OnWeakspotDestroy(evt: ref<WeakspotDestroyedEvent>) -> Bool {
  this.TandemDisarmOnProxy();
  return wrappedMethod(evt);
}

// job thread safe: as OnWeakspotDestroy above
@wrapMethod(ScriptedWeakspotObject)
public final func DestroyWeakspot(opt instigator: wref<GameObject>) -> Void {
  this.TandemDisarmOnProxy();
  wrappedMethod(instigator);
}

// Guest: the proxy whose grab last held our V (TandemCombat.HeldInGrab),
// and when (engine time).
@addField(PlayerPuppet)
public let tandemGrabbedBy: EntityID;

@addField(PlayerPuppet)
public let tandemGrabbedAt: Float;

@wrapMethod(DamageSystem)
private final func DealDamages(hitEvent: ref<gameHitEvent>) {
  let game = GetGameInstance();
  // A remote player's puppet never takes damage here: an NPC's owner sends
  // its hit to that player's game, any game its own V's hits under
  // friendly fire (Outcomes.reds); that game applies it to its V.
  let victim = TandemCombat.PuppetPlayer(game, hitEvent.target);
  if victim != 0u {
    this.TandemDealOnPuppet(game, victim, hitEvent);
    return;
  }
  // Guest: a proxy attacks nobody (the host's NPC does, as PlayerHit), but
  // for the blows of a paired grab that holds our V, which only our game
  // plays (TandemCombat.PairedBlow).
  if TandemOutcomes.IsProxyComputed(game, hitEvent) {
    if TandemCombat.PairedBlow(game, hitEvent) {
      let had = TandemCombat.Health(game, hitEvent.target);
      wrappedMethod(hitEvent);
      let left = TandemCombat.Health(game, hitEvent.target);
      TandemNative.LogDebug(s"combat: npc hit applied to our V: \(hitEvent.attackComputed.GetTotalAttackValue(gamedataStatPoolType.Health)) damage, health \(had) -> \(left) (a paired grab's blow, type \(EnumInt(hitEvent.attackData.GetAttackType())), \(TandemCombat.PairedBlowOf(game, hitEvent)))");
      return;
    }
    // An enemy's shot at our V, left to our game, that struck the car we
    // drive: its damage is dealt here and nowhere else.
    if TandemCombat.HandedShotOnCar(game, hitEvent) {
      wrappedMethod(hitEvent);
      TandemNative.LogDebug(s"combat: an enemy's shot at us hit our car: \(hitEvent.attackComputed.GetTotalAttackValue(gamedataStatPoolType.Health)) damage, health \(TandemCombat.Health(game, hitEvent.target))");
      return;
    }
    TandemCombat.DropProxyOwn(game, hitEvent);
    return;
  }
  // Guest: the host's NPC's hit on our V, applied here like any other.
  if TandemCombat.IsForwarded(game, hitEvent) {
    let before = TandemCombat.Health(game, hitEvent.target);
    // Never more than the sender computed (a stand-in record's multipliers).
    TandemCombat.CapForwarded(game, hitEvent);
    TandemPartnerFire.Cap(game, hitEvent);
    // A boss's pair's blow: what of it lands (combat::PairBlow).
    let pair = TandemCombat.CapPairBlow(game, hitEvent, before);
    wrappedMethod(hitEvent);
    let after = TandemCombat.Health(game, hitEvent.target);
    TandemNative.LogDebug(s"combat: npc hit applied to our V: \(hitEvent.attackComputed.GetTotalAttackValue(gamedataStatPoolType.Health)) damage, health \(before) -> \(after)\(pair)");
    return;
  }
  // What a partner's hit left burning on our V ticks: held as a hit is.
  if TandemPartnerFire.TickOnUs(game, hitEvent) {
    TandemPartnerFire.Cap(game, hitEvent);
  }
  let burner = TandemCombat.ProxyTick(game, hitEvent);
  if burner != 0u {
    let had = TandemCombat.Health(game, hitEvent.target);
    wrappedMethod(hitEvent);
    TandemNative.LogDebug(s"combat: npc \(burner)'s effect on our V ticks: \(hitEvent.attackComputed.GetTotalAttackValue(gamedataStatPoolType.Health)) damage, health \(had) -> \(TandemCombat.Health(game, hitEvent.target))");
    return;
  }
  // Our V's fire on a weak spot of a proxy (a boss's plate): it breaks on
  // our screen as alone, and what it lost goes to the NPC's owner, whose
  // real one takes it (its fact, the boss's next phase: TandemWeakSpots).
  let spot = hitEvent.target as WeakspotObject;
  let spotNpc = TandemCombat.SpotNpc(game, spot, hitEvent);
  if spotNpc != 0u {
    let had = TandemWeakSpots.Health(game, spot);
    // The pool's change is a request the game applies later: read right
    // after, it is often unchanged. What the hit takes, measured first (not
    // applied), stands in then.
    let measured = TandemWeakSpots.Measure(game, hitEvent, spot);
    wrappedMethod(hitEvent);
    TandemWeakSpots.Hit(game, hitEvent, spot, spotNpc, had, measured);
    return;
  }
  let npc = TandemCombat.ProxyNpc(game, hitEvent.target);
  if npc == 0u {
    // Our own V's hit on a shared NPC we run (whose kill it is: KillerOf;
    // our V's part in it: Assists.reds).
    TandemCombat.NoteOwnHit(game, hitEvent);
    TandemAssists.OwnHit(game, hitEvent);
    wrappedMethod(hitEvent);
    // Guest: a proxy's shot (Shots.reds) hit our V, by our game's decision.
    let shots = TandemShots.Of(game);
    if IsDefined(shots) {
      shots.Report(hitEvent);
    }
    return;
  }
  // Its body keeps when our V hit it: only such a copy turns its gang here
  // (TandemAnger.CopysOwn). Vanilla's own stamp comes with the damage event,
  // which DealOnProxy never queues.
  TandemCombat.NoteOwnHit(game, hitEvent);
  TandemCombat.DealOnProxy(game, npc, hitEvent);
}

// A hit on a remote player's puppet: sent to that player's game when it is
// ours to send, or our blast's share of it to a partner; a boss's grab of
// ours that found its capsule is that game's to make, its pair's blows ours
// to send (Grabs.reds PairHit).
@addMethod(DamageSystem)
private final func TandemDealOnPuppet(game: GameInstance, victim: Uint32, hitEvent: ref<gameHitEvent>) -> Void {
  let pair = TandemGrabs.PairHit(game, hitEvent);
  if pair == 1 {
    return;
  }
  if pair == 2 {
    // A blow of a boss's pair of ours with that V's puppet: ours to decide,
    // sent as any hit of ours (that V's game drops its proxy's own blows).
    if TandemCombat.OursToSend(game, hitEvent) {
      TandemCombat.SendPlayerHit(game, victim, hitEvent, this.GetArmorPenetrationValue(hitEvent.attackData.GetWeapon(), hitEvent));
      TandemNative.LogDebug(s"grabs: our pair's blow on player \(victim)'s puppet sent to their game: \(hitEvent.attackComputed.GetTotalAttackValue(gamedataStatPoolType.Health)) damage");
    }
    return;
  }
  if TandemCombat.OursToSend(game, hitEvent) && TandemCombat.ForwardsToPlayer(hitEvent, game) {
    TandemCombat.SendPlayerHit(game, victim, hitEvent, this.GetArmorPenetrationValue(hitEvent.attackData.GetWeapon(), hitEvent));
    // Our companions stand by that V (Reactions.reds).
    TandemReactions.RallyCompanions(game, hitEvent.attackData.GetInstigator(), hitEvent.target);
  } else if TandemOutcomes.HurtsPartner(game, hitEvent) {
    TandemOutcomes.SendAreaHit(game, victim, hitEvent);
  }
}

// Instant kills (finishers, the Kill flag) skip DealDamages: the game sets
// the target's health to its minimum here. On a proxy, the host does it; on
// a guest's puppet (host), that player's game does.
@wrapMethod(DamageSystem)
private final func ProcessInstantKill(hitEvent: ref<gameHitEvent>) {
  let game = GetGameInstance();
  if this.TandemKillsPuppet(game, hitEvent) {
    return;
  }
  let npc = TandemCombat.ProxyNpc(game, hitEvent.target);
  if npc == 0u || hitEvent.projectionPipeline || !hitEvent.attackData.HasFlag(hitFlag.Kill) {
    wrappedMethod(hitEvent);
    return;
  }
  TandemCombat.InstantKillOnProxy(game, npc, hitEvent);
}

// Host: an instant kill of a guest's puppet, sent to its player's game
// (true: handled).
@addMethod(DamageSystem)
private final func TandemKillsPuppet(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Bool {
  // A puppet is a V: an NPC's power to kill NPCs outright (CanInstaKillNPCs,
  // DamageManager.ModifyHitData: for any target but a player) is not its
  // to use on it, as on our own V. Only the hit's own data changes.
  if hitEvent.attackData.HasFlag(hitFlag.Kill) && TandemCombat.OnPuppet(game, hitEvent) {
    hitEvent.attackData.RemoveFlag(hitFlag.Kill, n"CanInstaKillNPCs ability");
  }
  if !hitEvent.projectionPipeline && hitEvent.attackData.HasFlag(hitFlag.Kill) && TandemCombat.OnPuppet(game, hitEvent) {
    TandemCombat.InstantKillOnPuppet(hitEvent);
    if TandemCombat.ForwardsToPlayer(hitEvent, game) {
      TandemCombat.SendPlayerHit(game, TandemCombat.PuppetPlayer(game, hitEvent.target), hitEvent, this.GetArmorPenetrationValue(hitEvent.attackData.GetWeapon(), hitEvent));
    }
    return true;
  }
  return false;
}

// Status effects our V puts on a proxy, decided by our game's rules
// (application chance, buildup, our perks, the target's immunities), and
// whatever put them (hits, quickhacks): they stay on the proxy (their look,
// their damage ticks, which reach the host as hits) and go to the host for
// what they do to the real NPC. The status effect system applies them a
// frame after the hit, so they are caught here, not in the damage pipeline.
@wrapMethod(NPCPuppet)
protected cb func OnStatusEffectApplied(evt: ref<ApplyStatusEffectEvent>) -> Bool {
  TandemNative.HookRan(n"Combat.NPCPuppet.OnStatusEffectApplied");
  // The NPC's owner: another V's one-punch slow motion stays theirs, and a
  // V's way out of combat lets only that V go (Outcomes.reds, Stealth.reds:
  // the Relic).
  if TandemOutcomes.IsGuestsOnePunch(this, evt) {
    let outcomes = TandemOutcomes.Of(this.GetGame());
    if IsDefined(outcomes) {
      outcomes.DropOnePunchSlowMo();
    }
  }
  let others = TandemStealth.OthersHunted(this, evt);
  let result = wrappedMethod(evt);
  TandemStealth.HuntAgain(this, others);
  // A V is never crippled or dismembered (Outcomes.reds KeepsLimbs).
  if IsDefined(evt.staticData) && TandemOutcomes.IsLimbEffect(evt.staticData) && TandemOutcomes.KeepsLimbs(this, s"status effect \(TandemNames.Of(evt.staticData.GetID()))") {
    StatusEffectHelper.RemoveStatusEffect(this, evt.staticData.GetID());
    return result;
  }
  TandemAssists.Put(this, evt);
  // A breach's daemons are run by the NPC's owner from the breach itself
  // (Breach.reds): never forwarded from a proxy as well.
  if TandemCombat.ForwardsEffect(this, evt) {
    TandemCombat.ForwardEffect(this, evt);
  }
  return result;
}

// Host: a remote player's puppet is invulnerable here (its record's), so
// the game would end each hit on it now, as "no damage". Its hits must go
// on to DealDamages, where they are sent to that player's game (above).
// Guest: so must our V's hits on a proxy, whose protection is its owner's
// to apply (TandemCombat.OwnerJudgesProtection).
@wrapMethod(DamageSystem)
private final func InvulnerabilityCheck(hitEvent: ref<gameHitEvent>, cache: ref<CacheData>) {
  let game = GetGameInstance();
  if TandemCombat.PuppetPlayer(game, hitEvent.target) != 0u || TandemCombat.OwnerJudgesProtection(game, hitEvent) {
    return;
  }
  wrappedMethod(hitEvent, cache);
}

// Every hit on a puppet, and the end of each forwarded hit on our V (the
// hits that never reached DealDamages: dodged, evaded, blocked, immune).
@wrapMethod(DamageSystem)
private final func ProcessPipeline(hitEvent: ref<gameHitEvent>, cache: ref<CacheData>) {
  let game = GetGameInstance();
  // A body of ours on its way out (TandemEntities.Delete): nobody's any
  // more, no hit on it is dealt or paid.
  if IsDefined(hitEvent.target) && TandemWheels.BodyLeaving(hitEvent.target.GetEntityID()) {
    return;
  }
  if TandemCombat.DecidedElsewhere(game, hitEvent) {
    return;
  }
  // A hit another V took, shown on its puppet (HitsTaken.reds): its
  // player's game ran it, ours only lets the body react.
  if TandemHitsTaken.IsShown(game, hitEvent) {
    wrappedMethod(hitEvent, cache);
    TandemHitsTaken.Forget(game, hitEvent);
    return;
  }
  if TandemCombat.NotOurs(game, hitEvent) {
    return;
  }
  TandemCombat.EntersOnPuppet(game, hitEvent);
  // Guest: a hit on a proxy goes to the host once its pipeline has ended,
  // with the poise PostProcess took.
  let outcomes = TandemOutcomes.Of(game);
  let proxy = TandemCombat.ProxyNpc(game, hitEvent.target) != 0u;
  let poise = proxy && IsDefined(outcomes) ? outcomes.Began(hitEvent) : 0.0;
  wrappedMethod(hitEvent, cache);
  TandemPartnerFire.Ended(game, hitEvent);
  if proxy && IsDefined(outcomes) {
    outcomes.Ended(hitEvent, poise);
  }
  if IsDefined(outcomes) {
    outcomes.Unended(hitEvent);
    outcomes.Forget(hitEvent);
  }
  // A proxy's attack on our V we blocked or parried: the NPC recoils in its
  // owner's game (Outcomes.reds).
  TandemOutcomes.ReportDefence(game, hitEvent);
  // A hit that took health of our V: the others show it on our puppet as
  // the hit it was (HitsTaken.reds).
  TandemHitsTaken.Ours(game, hitEvent);
  TandemCombat.EndForwarded(game, hitEvent);
}

// ---- host: the target's side of a hit on a puppet is its player's game's ----
// (final.reds 84603-84618 ModifyHitData, 84914 Process, 86213 and 86390.)

@wrapMethod(DamageSystem)
private final func ProcessDamageReduction(hitEvent: ref<gameHitEvent>) {
  if TandemCombat.OnPuppet(GetGameInstance(), hitEvent) {
    return;
  }
  wrappedMethod(hitEvent);
}

@wrapMethod(DamageSystem)
private final func ProcessDodge(hitEvent: ref<gameHitEvent>) {
  if TandemCombat.OnPuppet(GetGameInstance(), hitEvent) {
    return;
  }
  wrappedMethod(hitEvent);
}

@wrapMethod(DamageSystem)
private final func ProcessEvasion(hitEvent: ref<gameHitEvent>) {
  if TandemCombat.OnPuppet(GetGameInstance(), hitEvent) {
    return;
  }
  wrappedMethod(hitEvent);
}

@wrapMethod(DamageSystem)
private final func ProcessMitigation(hitEvent: ref<gameHitEvent>) {
  if TandemCombat.OnPuppet(GetGameInstance(), hitEvent) {
    return;
  }
  wrappedMethod(hitEvent);
}

@wrapMethod(DamageSystem)
private final func ProcessPlayerIncomingDamageMultiplier(hitEvent: ref<gameHitEvent>) {
  let game = GetGameInstance();
  if TandemCombat.OnPuppet(game, hitEvent) {
    return;
  }
  // Guest: a stand-in attack (TandemCombat.AttackRecord) is not the one the
  // sender's NPC made: its multiplier for a V as target is not applied, the
  // police's is (final.reds 84831).
  if TandemCombat.IsForwarded(game, hitEvent) && TandemCombat.IsStandIn(hitEvent.attackData.GetAttackDefinition().GetRecord()) {
    if IsDefined(hitEvent.target as PlayerPuppet) {
      hitEvent.attackComputed.MultAttackValue(PreventionSystem.GetDamageToPlayerMultiplier(game));
    }
    return;
  }
  wrappedMethod(hitEvent);
}

@wrapMethod(DamageSystem)
private final func CalculateTargetModifiers(hitEvent: ref<gameHitEvent>) {
  if TandemCombat.OnPuppet(GetGameInstance(), hitEvent) {
    return;
  }
  wrappedMethod(hitEvent);
}

@wrapMethod(DamageSystem)
private final func ProcessBlockAndDeflect(hitEvent: ref<gameHitEvent>) {
  if TandemCombat.OnPuppet(GetGameInstance(), hitEvent) {
    return;
  }
  wrappedMethod(hitEvent);
}

// ---- guest: the attacker's side of a forwarded hit is the host's ----

@wrapMethod(DamageSystem)
private final func ConvertDPSToHitDamage(hitEvent: ref<gameHitEvent>) {
  let outcomes = TandemOutcomes.Of(GetGameInstance());
  if TandemCombat.IsForwarded(GetGameInstance(), hitEvent) {
    // The sender's damage, should our engine have left it none (§13.200).
    TandemCombat.StartForwarded(GetGameInstance(), hitEvent);
    return;
  }
  if IsDefined(outcomes) && outcomes.IsStrike(hitEvent) {
    return;
  }
  wrappedMethod(hitEvent);
}

@wrapMethod(DamageSystem)
private final func CalculateSourceModifiers(hitEvent: ref<gameHitEvent>, cache: ref<CacheData>) {
  if TandemCombat.IsForwarded(GetGameInstance(), hitEvent) {
    return;
  }
  wrappedMethod(hitEvent, cache);
}

@wrapMethod(DamageSystem)
public final func ProcessEffectiveRange(hitEvent: ref<gameHitEvent>) {
  if TandemCombat.IsForwarded(GetGameInstance(), hitEvent) {
    return;
  }
  wrappedMethod(hitEvent);
}

@wrapMethod(DamageSystem)
protected final func GetArmorPenetrationValue(weapon: ref<WeaponObject>, hitEvent: ref<gameHitEvent>) -> Float {
  let pierce = 0.0;
  if TandemCombat.ForwardedPierce(GetGameInstance(), hitEvent, pierce) {
    return pierce;
  }
  return wrappedMethod(weapon, hitEvent);
}
