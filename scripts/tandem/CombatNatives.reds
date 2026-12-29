// Hit outcomes' natives (plugin/src/combat_natives.cpp). Keep the two in
// sync: tools/check-natives.py checks them with Natives.reds.

public native struct TandemFightEvent {
  // 1 (host) a guest's strike on our NPC (npc, player, damage, poise,
  // minHealth, flags: proto::kStrike*, attackType, zone, part, shape:
  // the hit shape's EHitReactionZone (255 none), EAIDismembermentBodyPart,
  // EHitShapeType; attack); 2 a host NPC's wound (npc, player: whose hit,
  // part: gameDismBodyPart, shape: gameDismWoundType, x y z); 3 a host NPC's
  // poise (npc, poise 0..1); 4 the session's difficulty (level:
  // gameDifficulty); 5 another V's hit on our V (player: whose,
  // physical..chemical, attackType, flags: proto::kHit*, attack, weapon);
  // 6 another V's throw (player, id, level: 0 grenade 1 knife 2 launcher
  // round 3 smart round, flags: proto::kThrow*, attack: the item, x y z the
  // origin, dx dy dz the velocity, npc / target: the NPC / V it homes on);
  // 7 its end (player, id, level: 0 exploded 1 stuck 2 gone, x y z); 8 the
  // session's rules (flags: proto::kRule*; level: the health percent per
  // extra player of enemy scaling); 9 (host) a guest blocked (level 1) or
  // parried (2) our NPC's attack (player, npc).
  // 10 the session's level (level: the mean of its players' levels; player:
  // how many they are); 11 (guest) a host NPC's power level (npc; damage:
  // the level). Levels.reds takes the last two. 12 an owner's word on one
  // of its NPCs: how many players it is scaled for (npc, player: the
  // count; Scaling.reds). 13 where another V's throw is now (player, id,
  // x y z, dx dy dz its velocity: zero when it lies still). 14 (owner)
  // another V's fire on a weak spot of our NPC (npc, player, damage: the
  // share of its health it lost, percent; level: its index; attack: its
  // Weakspot record). 15 (owner) our NPC netrunner's trace on player's V
  // ran to its end (npc, player). 16 another game's boss's scripted state
  // changed (npc; damage: its health then, fraction; level: how many
  // effects; BossEffects and BossSpots hold them: Bosses.reds). 17 the
  // NPC npc's scripted kill of our V (player; x y z: where it sends it).
  // 18 an owner's NPC's rarity (npc; level: gamedataNPCRarity, 9 none;
  // damage: its HitShapeArmor over its Armor; poise: its
  // DamageReductionExplosion; Levels.reds).
  native let kind: Int32;
  native let npc: Uint32;
  native let player: Uint32;
  native let damage: Float;
  native let poise: Float;
  native let minHealth: Float;
  native let flags: Int32;
  native let attackType: Int32;
  native let zone: Int32;
  native let part: Int32;
  native let shape: Int32;
  native let level: Int32;
  native let attack: TweakDBID;
  native let weapon: TweakDBID;
  native let physical: Float;
  native let thermal: Float;
  native let electric: Float;
  native let chemical: Float;
  // where it landed, and its direction (plain floats: no Vector4 in a native struct)
  native let x: Float;
  native let y: Float;
  native let z: Float;
  native let dx: Float;
  native let dy: Float;
  native let dz: Float;
  native let id: Uint32;
  native let target: Uint32;
  // 1 with proto::kStrikeByNpc: the striker's NPC (0: one with no session id).
  native let attacker: Uint32;
  // 1 with kStrikeByDevice: the device's entity; kStrikeByVehicle: the
  // world vehicle's TrafficId (0: none).
  native let source: Uint64;
}

// What a boss's behaviour did that its proxies must do (Bosses.reds): an
// AI event its components heard; a scripted kill of its target (where it
// sends it).
public native struct TandemBossAiEvent {
  native let entity: EntityID;
  native let name: CName;
  // Its behaviour sent it again within a second: a pulse (bosses::PulseBook).
  native let pulse: Bool;
}

public native struct TandemBossKill {
  native let npc: EntityID;
  native let target: EntityID;
  native let x: Float;
  native let y: Float;
  native let z: Float;
}

// An attack of an NPC of ours at a puppet that only that V's game lands
// (Shots.reds hands it over): the AI's sub action that made it. `landed`:
// instead, such an attack's hit found the puppet's capsule here
// (TandemCombatRules.OwnersGrab), no action.
public native struct TandemHandedAttack {
  native let npc: EntityID;
  native let target: EntityID;
  native let action: TweakDBID;
  native let landed: Bool;
}

public native class TandemFight extends IScriptable {
  // Our hit on another game's NPC: our V's, or (flags proto::kStrikeByNpc,
  // 1024) our NPC attacker's, merged per pair (combat::NpcStrikeMerger).
  public static native func SendStrike(npc: Uint32, damage: Float, poise: Float, minHealth: Float, flags: Int32, attackType: Int32, zone: Int32, part: Int32, shape: Int32, attack: TweakDBID, position: Vector4, direction: Vector4, attacker: Uint32, source: Uint64)
  public static native func SendWound(npc: Uint32, player: Uint32, part: Int32, wound: Int32, position: Vector4)
  public static native func SendPoise(npc: Uint32, poise: Float)
  public static native func SendDifficulty(level: Int32)
  // Our V's hit on another V; `at`: its attack's time (a shot's own mark).
  public static native func SendAreaHit(player: Uint32, physical: Float, thermal: Float, electric: Float, chemical: Float, attackType: Int32, flags: Int32, position: Vector4, direction: Vector4, attack: TweakDBID, weapon: TweakDBID, at: Float)
  // Such a hit on ours: the number of its shot (one pull of the trigger,
  // however many pellets), and what of its damage lands, the hits of one
  // shot sharing `cap` (combat::PartnerShots). Any thread.
  public static native func PartnerShot(player: Uint32, flags: Int32) -> Uint32
  public static native func PartnerLands(shot: Uint32, damage: Float, cap: Float, whole: Bool) -> Float
  // That shot leaves an effect on our V (kind 1 burn, 2 poison, 3 shock, 4
  // bleed), and what of a tick of one lands: `cap` for the attack, its hits and
  // its ticks together. `now`: simulated time, seconds. PartnerForget: our V
  // went down or got up, what was left on it is over.
  public static native func PartnerLeft(shot: Uint32, player: Uint32, kind: Int32, lands: Float, now: Float) -> Void
  public static native func PartnerTicks(player: Uint32, kind: Int32, damage: Float, cap: Float, now: Float) -> Float
  public static native func PartnerForget() -> Void
  public static native func SendThrow(id: Uint32, kind: Int32, flags: Int32, item: TweakDBID, origin: Vector4, velocity: Vector4, npc: Uint32, at: Uint32)
  public static native func SendThrowEnd(id: Uint32, how: Int32, position: Vector4)
  // Where a throw of ours is now (a few times a second in flight); and what a copy at `copy` does about the real one's word: 0
  // nothing, 1 lie there, 2 fly on from there.
  public static native func SendThrowPath(id: Uint32, position: Vector4, velocity: Vector4)
  public static native func PathFix(copy: Vector4, position: Vector4, velocity: Vector4) -> Int32
  // Whether a thrown blade asked to go goes: a copy of another V's only at
  // its owner's word (combat::BladeGoes). Any thread.
  public static native func BladeGoes(copy: Bool, ownersWord: Bool) -> Bool
  // Host: tandem.ini's rules sent; the same as a line (to compare with what
  // was sent, and for the log); the session's as this game knows them.
  public static native func SendRules()
  public static native func ConfiguredRules() -> String
  public static native func RulesText() -> String
  public static native func FriendlyFire() -> Bool
  // The session's level gap (the host's level_gap; 0: the plain mean).
  public static native func LevelGap() -> Int32
  public static native func SendDefended(npc: Uint32, how: Int32)
  public static native func SendWeakSpot(npc: Uint32, record: TweakDBID, index: Int32, drain: Float)
  public static native func SendTraced(npc: Uint32)
  public static native func SendHackDone(npc: Uint32)
  // Owner: one of our bosses' scripted state (bosses.md): its health
  // (fraction), the effects its scripts read, each weak spot's health in
  // percent (-1 unread). Another game's: what its owner said last.
  public static native func SendBossState(npc: Uint32, health: Float, effects: array<TweakDBID>, spots: array<Int32>)
  public static native func BossEffects(npc: Uint32) -> array<TweakDBID>
  public static native func BossSpots(npc: Uint32) -> array<Int32>
  // Owner: one of our NPCs' attitude to each V (TandemNpcRules.AttitudeMask),
  // when it changes. Another game's: what its owner said last (never said:
  // every V unknown).
  public static native func SendNpcAttitude(npc: Uint32, towards: Int32)
  public static native func NpcAttitudes(npc: Uint32) -> Int32
  public static native func ForgetBoss(npc: Uint32)
  // Any thread: a boss's AI event or scripted kill, queued for the tick.
  public static native func QueueBossAiEvent(entity: EntityID, component: CName, name: CName)
  public static native func QueueBossKill(npc: EntityID, target: EntityID, position: Vector4)
  public static native func TakeBossAiEvents() -> array<TandemBossAiEvent>
  public static native func TakeBossKills() -> array<TandemBossKill>
  // Any thread: an attack of ours at a puppet that only its V's game lands,
  // queued for the tick (Shots.reds).
  public static native func QueueHandedAttack(npc: EntityID, target: EntityID, action: TweakDBID)
  // Any thread (the damage pipeline): such an attack's hit found the
  // puppet's capsule here, queued for the same tick.
  public static native func QueueGrabLanded(npc: EntityID, target: EntityID)
  public static native func TakeHandedAttacks() -> array<TandemHandedAttack>
  // Owner: our NPC's scripted kill of that player's V (ScriptedKill).
  public static native func SendScriptedKill(player: Uint32, npc: Uint32, position: Vector4)
  // Owner: that player's hit left our NPC defeated, alive (NpcDefeat).
  public static native func SendNpcDefeat(npc: Uint32, by: Uint32)
  public static native func MeleeHold(npc: Uint32) -> Float
  public static native func StaleThrows() -> Int32
  public static native func TakeEvents() -> array<TandemFightEvent>
  public static native func StrikeLoss(health: Float, maxHealth: Float, damage: Float, flags: Int32, minHealth: Float, immortal: Bool) -> Float
  // Whether that strike kills the NPC outright (combat::StrikeKills):
  // never an immortal one, a non-lethal strike, or one to defeat first.
  public static native func StrikeKills(flags: Int32, loss: Float, health: Float, immortal: Bool, defeatFirst: Bool) -> Bool
}

// Combat's rules (plugin/src/combat_rules_natives.cpp, tandem/combat.hpp,
// its doctests). Pure: any thread.
public native class TandemCombatRules extends IScriptable {
  // Whether a hit on our V is an enemy's (scaling::IsEnemyHit), for the
  // host's enemy damage. by: 0 nobody, 1 a V, 2 an NPC, 3 a device, 4 a
  // vehicle (its driver's attitude).
  public static native func IsEnemyHit(by: Int32, hostile: Bool, scripted: Bool) -> Bool
  // What that hit of `damage` is multiplied by: without a weapon, what
  // `times` adds stops at the one-shot share (scaling::EnemyHitTimes).
  public static native func EnemyHitTimes(times: Float, damage: Float, weapon: Bool, oneShot: Float) -> Float
  // Guest: a hit another game computed, on our V. What our rules may raise
  // it by (the police's and the record's multipliers, each at least 1); each
  // damage type at most the sender's times that, 1 % and 1 point over (a
  // stand-in record's: the sender's own), then scaled down to the one-shot
  // cap (> 0) when over it.
  public static native func Allowance(prevention: Float, recordMultiplier: Float) -> Float
  public static native func CapForwarded(values: array<Float>, sent: array<Float>, standIn: Bool, allowance: Float, oneShotCap: Float) -> array<Float>
  // Guest: the damage a forwarded hit starts our pipeline with: the
  // sender's when our engine left it none and the sender's had some.
  public static native func StartForwarded(values: array<Float>, sent: array<Float>) -> array<Float>
  // The NPC's owner: which weak spot another V's fire took: the one at
  // `index` when of the hit's record, else the first of it not dead (-1).
  public static native func PickSpot(index: Int32, matches: array<Bool>, dead: array<Bool>) -> Int32
  // The NPC's owner: whom one of our NPC's shots is at (AIWeapon.Fire): 0
  // nobody, 1 the target it names, 2 its combat target (a point within 3 m
  // of it, given with no target).
  public static native func ShotAim(named: Bool, combatTarget: Bool, point: Bool, distance: Float) -> Int32
  // Guest: our hit on a proxy: 0 not the last of its health, 1 a kill, 2 a
  // knock-out (non-lethal, its defeat mechanic on: its owner's word follows).
  public static native func LastBlow(damage: Float, health: Float, nonlethal: Bool, defeatMechanic: Bool) -> Int32
  // Every game: our V's combat by who hunts it (Hunted.reds), held in it for a
  // tracker of this game, or hunted by the others' word, or by somebody found
  // here: 0 as it is, 1 in and 2 out (only once the engine's count is lost), 3
  // as it is, but nobody known hunts it for `quietFor` seconds.
  public static native func HuntWord(held: Bool, others: Bool, found: Bool, countLost: Bool, quietFor: Float) -> Int32
  // Every game: whether our NPCs see a remote V's puppet (its grafted
  // visible object on): unless its V's camo is on (stealth flags bit 1) or
  // it watches the host's moment.
  public static native func PuppetSeen(stealthFlags: Int32, spectating: Bool) -> Bool
  // Every game: how high over its feet our NPCs look at a remote V's puppet
  // (its visible object's local height): vanilla V's chest point, `crouch`
  // crouched (stealth flags bit 4); vanilla's 1.3 and 0.6 for none above 0.
  public static native func PuppetSightHeight(stealthFlags: Int32, chest: Float, crouch: Float) -> Float
  // Every game: how far from our V our NPC's senses trace every target, a
  // puppet too (their tick distance override; 0: none, vanilla's -1): our
  // V's distance and a margin while it is alive and hostile to a puppet or
  // within 50 m of one; farther than that the engine traces our V alone.
  public static native func PuppetSightTick(alive: Bool, hostileToPuppet: Bool, puppetMetres: Float, ourVMetres: Float) -> Float
  // Every game: since when our NPC has seen a remote V's puppet, sampled
  // each round (-1: not now; kept through a moment lost).
  public static native func PuppetSeenSince(seen: Bool, since: Float, last: Float, now: Float, cooldown: Float) -> Float
  // Every game: the continuous line of sight our NPC's shot at a puppet
  // reads: the engine's, or the NPC's own sight counted as the engine
  // counts V's, nothing while it does not see the puppet.
  public static native func PuppetLineOfSight(engineRead: Bool, engineValue: Float, seen: Bool, since: Float, last: Float, now: Float, cooldown: Float, minimum: Float, rate: Float) -> Float
  // Guest: a proxy's own hit kept: on our V while our V is held in a paired
  // grab (a workspot tagged Grab), which the owner's game cannot play with
  // our puppet.
  public static native func KeepsProxyHit(onOurV: Bool, ourVGrabbed: Bool) -> Bool
  // Guest: our V in a proxy's paired grab for one of its hits: its workspot
  // tagged Grab, the grab attack itself, or an effect with gameplay that
  // proxy's grab put on it still worn.
  public static native func InPairedGrab(grabTag: Bool, grabAttack: Bool, heldByItsGrab: Bool) -> Bool
  // The NPC's owner: an attack of ours (its record's effect name and tag)
  // that only its target's game lands: a grab whose sweep finds a player
  // alone, a puppet only by V's capsule (OwnersGrab). Handed to that V's
  // game (NpcShotAt, melee).
  public static native func OnlyTargetsGameLands(effectName: CName, effectTag: CName) -> Bool
  // Guest: a grab a proxy's own behaviour tree starts is refused; it makes
  // only the grabs its owner hands it (Shots.reds Grab).
  public static native func RefusesProxyGrab(proxy: Bool, grab: Bool, handed: Bool) -> Bool
  // The NPC's owner: a boss's grab at a puppet, each tick until decided: 0
  // hand it to that V's game (landed here, or not ours to decide), 1 hold
  // (its sweep may still find the puppet's capsule), 2 drop (it missed).
  public static native func OwnersGrab(ownerDecides: Bool, landed: Bool, age: Float) -> Int32
  // The NPC's owner: whether our own sweep decides a boss's grab at a puppet
  // (owner_grab on, the puppet carries V's capsule, fewer than 3 misses in a
  // row).
  public static native func OwnerDecidesGrab(ownerGrabOn: Bool, puppetHasCapsule: Bool, missesInARow: Int32) -> Bool
  // The NPC's owner: a hit on a remote V's puppet as a boss's pair sees it:
  // 0 not the pair's, 1 the grab (queued, not sent), 2 a blow of our pair
  // (sent to that V's game as a hit).
  public static native func OwnersPairHit(grab: Bool, heldByOurPair: Bool) -> Int32
  // Guest: a proxy's own hit on our V kept: its paired grab's; of a grab its
  // owner decided, the grab alone (the blows are the owner's).
  public static native func KeepsPairBlow(onOurV: Bool, ourVGrabbed: Bool, grabAttack: Bool, ownerDecided: Bool) -> Bool
  // Guest: a pair's blow its owner sent: held here, at most our V's health
  // left; the owner's pair holding our puppet but not our V here, nothing.
  public static native func PairBlow(values: array<Float>, health: Float, heldHere: Bool, ownersPair: Bool) -> array<Float>
  // Guest: our V out of a boss's pair now: no longer up, the pair its owner
  // decided over there (its NPC out of its workspot after 1 s), or past 20 s.
  public static native func LeavesPair(age: Float, up: Bool, ownerDecided: Bool, ownerInWorkspot: Bool) -> Bool
  // Owner: how our NPC's half of a pair with a puppet ends now: 0 it holds,
  // 1 our NPC left its workspot, 2 that V down or out, 3 that V left its
  // half, 4 its half never began (4 s), 5 past 20 s; 2 to 5 take our NPC out.
  public static native func OwnersPairEnd(age: Float, npcInWorkspot: Bool, victimUp: Bool, victimWasInHalf: Bool, victimInHalf: Bool) -> Int32
  // Guest: a stage of a proxy's own hit run here (0 damage, 1 hit reaction,
  // 2 status effects and returned damage): all for a paired grab's blow;
  // else no damage nor effects, and on our V a reaction only once defended.
  public static native func RunsProxyHitStage(stage: Int32, onOurV: Bool, ourVGrabbed: Bool, defended: Bool) -> Bool
  // Every game: an NPC's shot that struck a player's car here: 0 nothing (it
  // is another game's to count), 1 dealt to our car, 2 told to its driver's
  // game. handedToUs: its owner left it to our game (it aims at our V);
  // handedAway: ours, left to another.
  public static native func NpcShotOnCar(npcOwner: Uint32, carOwner: Uint32, you: Uint32, handedToUs: Bool, handedAway: Bool) -> Int32
  // Every game: what a hit on a proxy sends its owner (combat::ReportOf):
  // 0 nothing, 1 our V's strike, 2 our NPC's (kStrikeByNpc). striker: 0
  // another's, 1 our V, 2 an NPC our game runs; never on a friend of our
  // NPC, unless it may shoot through friends.
  // 3 our device's (kStrikeByDevice), 4 our vehicle's (kStrikeByVehicle);
  // striker 3 a device whose hit was real here, 4 a vehicle whose
  // collisions are ours; nothing for a hit every game plays on its own copy
  // (everyCopy: a barrel's blast, a trap).
  public static native func ReportOf(striker: Int32, friendly: Bool, friendlyFire: Bool, damage: Float, instantKill: Bool, everyCopy: Bool) -> Int32
  // Every game: a status effect on a proxy sent to its owner by who put it
  // (combat::ForwardsEffectOf): the same answers, a device's unless every
  // game plays it.
  public static native func ForwardsEffectOf(striker: Int32, everyCopy: Bool) -> Int32
  // Every game: who struck (combat::StrikerOf, as ReportOf's striker): a
  // vehicle's collision its driving V's, else the vehicle's game's when
  // ours; a device's our V's when our V set it off, a remote V's theirs,
  // else the device's; then our V, our NPC, nobody of ours.
  public static native func StrikerOf(instigator: Bool, byOurV: Bool, byRemoteV: Bool, byOurNpc: Bool, vehicleCollision: Bool, vehicleOurs: Bool, device: Bool) -> Int32
  // The proto::kStrikeBy* bits naming a reported striker (ReportOf's
  // answer; driver: the vehicle's driver has a session id).
  public static native func StrikerBy(report: Int32, driver: Bool) -> Int32
  // The owner: a status effect another game's striker (by: its kStrikeBy
  // bits) put on our NPC's proxy is put on our NPC (body: we have one of
  // that striker), but an NPC's damage over time with no body of it here
  // (combat::PutsStrikersEffect).
  public static native func PutsStrikersEffect(by: Int32, body: Bool, damageOverTime: Bool) -> Bool
  // Every game: a remote V's status effect worn for real by its puppet, a
  // mark with no gameplay (no stats, stat pools, items, non-visual
  // effectors or AI data): what NPCs read on their target (a boss's grab).
  public static native func WornForReal(known: Bool, stats: Int32, statPools: Int32, items: Int32, otherEffectors: Int32, aiData: Bool) -> Bool
  // Our V's part in an enemy a player brought down (Assists.reds): 0 none, 1
  // damage, 2 an effect of ours, 3 in the same car, 4 it fought beside.
  // share: percent; foughtAgo: it had our V for an enemy; deedAgo, deedMetres:
  // our V's part in another enemy, that far from it; helpAgo: our V reviving
  // or down. Seconds, < 0 never.
  public static native func TookPart(byPlayer: Bool, paid: Bool, elsewhere: Bool, metres: Float, boss: Bool, fighter: Bool, share: Float, hurtAgo: Float, effectAgo: Float, sameCar: Bool, foughtAgo: Float, deedAgo: Float, deedMetres: Float, helpAgo: Float) -> Int32
  // The share of its health (percent) that is a part.
  public static native func PartShare(boss: Bool) -> Float
}
