// Presence natives (plugin/src/presence_natives.cpp). Keep the two in sync:
// tools/check-natives.py checks them with Natives.reds.

public native struct TandemHeard {
  // presence::Kind: 1 step, 2 jump, 3 land, 4 draw, 5 holster, 6 hurt,
  // 7 down, 8 up, 9 ability on, 10 ability off, 11 climb, 12 vault, 13 dash,
  // 14 slide end
  native let kind: Int32;
  // step: gait (0 sneak, 1 walk, 2 run, 3 sprint) + 16 left foot + 32 ladder;
  // land and hurt: 0..2 how hard; abilities: proto::kTime* bits
  native let arg: Int32;
}

public native struct TandemCue {
  native let player: Uint32;
  // proto::CueKind: 1 a shot's end, 2 a melee swing landed, 3 a ricochet,
  // 4 a charge, 5 a ground slam, 6 chain lightning, 7 a cyberware explosion
  native let kind: Int32;
  // 1 left hand, 2 it ended on a character, 4 it hit nothing
  native let arg: Int32;
  native let x: Float;
  native let y: Float;
  native let z: Float;
}

// A hit another player's V took, as its game ran it (proto::HitTaken).
public native struct TandemHitTaken {
  native let player: Uint32;
  // proto::HitBy: 0 nobody we know, 1 a shared NPC, 2 a player
  native let by: Int32;
  native let attacker: Uint32;
  native let attack: TweakDBID;
  // gamedataAttackType
  native let attackType: Int32;
  // 1 melee, 2 it staggered the V, 4 it knocked it down, 8 critical
  native let flags: Int32;
  // EHitReactionZone and EHitShapeType of the hit shape, -1: none
  native let zone: Int32;
  native let shape: Int32;
  // the health it took, 0..1 of the V's whole
  native let share: Float;
  // where it landed, from the V's position; the way it went
  native let x: Float;
  native let y: Float;
  native let z: Float;
  native let dx: Float;
  native let dy: Float;
  native let dz: Float;
}

public native struct TandemNpcReaction {
  native let npc: Uint32;
  native let by: Uint32;
  // animHitReactionType, or 0: its ragdoll ended
  native let type: Int32;
  native let direction: Int32;
  native let intensity: Int32;
  native let bodyPart: Int32;
  native let variation: Int32;
  native let source: Int32;
  native let stance: Int32;
  native let moveSpeed: Int32;
  native let moveDirection: Int32;
  native let turns: Bool;
  native let angle: Float;
  native let x: Float;
  native let y: Float;
  native let z: Float;
}

// A voice line the game started on one of our entities (NpcVoices.reds).
// A trigger: context is its base name, with its variation and their number;
// a dialog line (spoken): its string id, VO context and expression.
public native struct TandemLocalVoice {
  native let entity: EntityID;
  native let context: CName;
  // seconds
  native let delay: Float;
  native let inVehicle: Bool;
  native let trigger: Bool;
  native let variation: Uint32;
  native let variations: Uint32;
  // locVoiceoverContext
  native let voContext: Int32;
  // A dialog line the engine started: its string id, its expression.
  native let spoken: Bool;
  native let line: Uint64;
  // locVoiceoverExpression
  native let expression: Int32;
}

// A voice line of an NPC we show (proto::NpcVoice); a trigger as above.
public native struct TandemNpcVoice {
  native let npc: Uint32;
  native let context: CName;
  // seconds
  native let delay: Float;
  native let inVehicle: Bool;
  native let trigger: Bool;
  native let variation: Uint32;
  native let variations: Uint32;
  // locVoiceoverContext
  native let voContext: Int32;
  // A dialog line the engine started: its string id, its expression.
  native let spoken: Bool;
  native let line: Uint64;
  // locVoiceoverExpression
  native let expression: Int32;
}

// A body at rest another game told (proto::CorpsePose).
public native struct TandemCorpse {
  native let npc: Uint32;
  native let x: Float;
  native let y: Float;
  native let z: Float;
  // radians
  native let yaw: Float;
}

public native struct TandemBearing {
  native let distance: Float;
  // radians: 0 ahead, positive to the right
  native let angle: Float;
  native let pitch: Float;
  native let inView: Bool;
  // 0 ahead, 1 right, 2 behind, 3 left
  native let side: Int32;
}

public native struct TandemScreenPoint {
  // from the top left corner, 0..1
  native let x: Float;
  native let y: Float;
  native let visible: Bool;
}

public native class TandemPresence extends IScriptable {
  public static native func Send(health: Float, flags: Int32) -> Bool;
  // Whether an enemy is noticing our V, from its meter's hostile part (0..100)
  // and what was said last.
  public static native func Noticed(was: Bool, meter: Float) -> Bool;
  // The record players of V's homes (RecordMusic.reds): whether our V's plays (its
  // scene's fact); whether a partner's, `metres` from us, is near; 1 we play a
  // partner's music, 2 hushed until none plays, 0 neither.
  public static native func PlaysRecord(fact: Int32, at: Vector4) -> Bool;
  public static native func RecordNear(was: Bool, plays: Bool, metres: Float) -> Bool;
  public static native func RecordStep(was: Int32, ours: Bool, beside: Bool) -> Int32;
  // How a partner's eyes glow (Eyes.reds): -1 none, at once; 0 none; 1 a call,
  // 2 its scanner, 3 its quickhack.
  public static native func Eyes(status: Int32, hidden: Bool, flags: Int32, abilities: Int32, uploads: Bool) -> Int32;
  public static native func Health(player: Uint32) -> Float;
  public static native func Flags(player: Uint32) -> Int32;
  public static native func SendCue(kind: Int32, arg: Int32, at: Vector4) -> Void;
  public static native func TakeCues() -> array<TandemCue>;
  public static native func SendHitTaken(by: Int32, attacker: Uint32, attack: TweakDBID, attackType: Int32, flags: Int32, zone: Int32, shape: Int32, share: Float, offset: Vector4, direction: Vector4) -> Void;
  public static native func TakeHitsTaken() -> array<TandemHitTaken>;
  public static native func Observe(player: Uint32, position: Vector4, dt: Float) -> array<TandemHeard>;
  public static native func FromMotion(kind: Int32) -> Bool;
  public static native func Forget(player: Uint32) -> Void;
  public static native func Flinch(player: Uint32, strength: Float, direction: Vector4, forward: Vector4) -> Void;
  public static native func SendNpcReaction(npc: Uint32, by: Uint32, type: Int32, direction: Int32, intensity: Int32, bodyPart: Int32, variation: Int32, source: Int32, stance: Int32, moveSpeed: Int32, moveDirection: Int32, turns: Bool, angle: Float, way: Vector4) -> Void;
  public static native func TakeNpcReactions() -> array<TandemNpcReaction>;
  // NPC voices (NpcVoices.reds). Any thread: QueueNpcVoice and
  // QueueNpcTriggerVoice only queue, IsNpcProxy and IsPuppet (a remote V's
  // puppet or an NPC proxy) only read; the others on the game thread.
  public static native func QueueNpcVoice(entity: EntityID, context: CName, delay: Float, inVehicle: Bool) -> Void;
  public static native func QueueNpcTriggerVoice(entity: EntityID, trigger: CName, variation: Uint32, variations: Uint32, voContext: Int32) -> Void;
  public static native func IsNpcProxy(entity: EntityID) -> Bool;
  public static native func IsPuppet(entity: EntityID) -> Bool;
  public static native func TakeLocalNpcVoices() -> array<TandemLocalVoice>;
  public static native func SendNpcVoice(npc: Uint32, context: CName, delay: Float, inVehicle: Bool) -> Void;
  public static native func SendNpcTriggerVoice(npc: Uint32, trigger: CName, variation: Uint32, variations: Uint32, voContext: Int32) -> Void;
  public static native func TakeNpcVoices() -> array<TandemNpcVoice>;
  // A dialog line the engine started on one of our entities (any thread:
  // only queues), sent for one of our shared NPCs; whether a line is voiced
  // here for the first time (it is from now) or was lately (game thread).
  public static native func QueueNpcLine(entity: EntityID, line: Uint64, voContext: Int32, expression: Int32) -> Void;
  public static native func SendNpcLine(npc: Uint32, line: Uint64, voContext: Int32, expression: Int32) -> Void;
  public static native func FirstVoicing(line: Uint64) -> Bool;
  public static native func LineHeard(line: Uint64) -> Bool;
  // Bodies at rest (Corpses.reds). Owner: a settled body's ragdoll read and
  // sent with its place ("" when sent, else why not). Every other game: the
  // bodies told, a copy's ragdoll laid as its owner's lies ("" when done,
  // else why not), and a body forgotten.
  public static native func SendCorpse(npc: Uint32, entity: ref<Entity>, position: Vector4, yaw: Float) -> String;
  // A body its owner cannot read (proto::CorpseSeen). Owner: the others asked
  // how it lies (AskCorpse), their answer taken, told to everyone and kept for
  // LayCorpse (TakeCorpseSeen: false, none yet). Every other game: the bodies
  // asked of us, and ours read and told to its owner ("" when sent, else why
  // not). SettleBody: what to do with one now, `metres` from our V, `since`
  // seconds after the last try (-1: none): 0 wait, 1 try, 2 it stays as it
  // fell, 3 try, not counted. MayMoveBody: whether one off its place may be
  // moved now, for our V may see it. CorpseOff: how far off the place told of
  // it a body lies (metres, up and down twice; -1: none told).
  public static native func AskCorpse(npc: Uint32) -> Void;
  public static native func TakeCorpseSeen(npc: Uint32) -> Bool;
  public static native func TakeCorpseAsks() -> array<Uint32>;
  public static native func AnswerCorpse(npc: Uint32, entity: ref<Entity>, position: Vector4, yaw: Float) -> String;
  public static native func SettleBody(metres: Float, inView: Bool, tries: Int32, since: Float, off: Float) -> Int32;
  public static native func MayMoveBody(metres: Float, inView: Bool, off: Float) -> Bool;
  public static native func CorpseOff(npc: Uint32, entity: ref<Entity>, position: Vector4, limbs: Int32) -> Float;
  public static native func TakeCorpses() -> array<TandemCorpse>;
  // `limbs`: those cut off the copy, a bit each (TandemOutcomes.PartOf's
  // indices): what a copy with fewer bodies lacks (presence::CutBodies).
  public static native func LayCorpse(npc: Uint32, entity: ref<Entity>, limbs: Int32) -> String;
  // A ledger death's body (Ledger.reds) laid as its owner's lies, by the
  // placed NPC's entity (proto::DeathPose). "" when done, else why not.
  public static native func LayDeathBody(placed: EntityID, entity: ref<Entity>) -> String;
  public static native func CorpseApart(npc: Uint32, entity: ref<Entity>, limbs: Int32) -> Float;
  public static native func CorpseDrift(npc: Uint32, entity: ref<Entity>) -> Float;
  public static native func ForgetCorpse(npc: Uint32) -> Void;
  // Owner: a body whose ragdoll could not be read lies as its copies do
  // (presence::UnreadLiesAsCopies: its death animation the last reaction it
  // sent, every copy playing it; not in a vehicle seat); the last death,
  // ragdoll (7, 6) or ragdoll's end (0) one of our NPCs sent (-1: none).
  public static native func UnreadLiesAsCopies(npc: Uint32, seated: Bool) -> Bool;
  public static native func LastDyingReaction(npc: Uint32) -> Int32;
  // How many bodies a body's owner told (-1: none), and an entity's
  // ragdoll has now (-1: none to read): a copy's cut against its owner's.
  public static native func CorpseBodies(npc: Uint32) -> Int32;
  public static native func RagdollBodies(entity: ref<Entity>) -> Int32;
  public static native func Status(life: Int32, place: Int32, tier: Int32, storyFlags: Int32, paused: Bool, flags: Int32, remote: Bool, silent: Bool) -> Int32;
  public static native func Bearing(camera: Vector4, forward: Vector4, halfFov: Float, target: Vector4) -> TandemBearing;
  public static native func Project(camera: Vector4, forward: Vector4, right: Vector4, halfFov: Float, vertical: Bool, aspect: Float, target: Vector4) -> TandemScreenPoint;
  public static native func RoundedMetres(distance: Float) -> Int32;
  // The nameplate at `distance`, by tandem.ini nameplates (0 near, 1 always,
  // 2 off): its opacity (0: not shown) and its scale.
  public static native func NameplateOpacity(distance: Float, mode: Int32) -> Float;
  public static native func NameplateScale(distance: Float, mode: Int32) -> Float;
  // The sign over a V standing in a menu or a remote view (Status 5, 6) at
  // `distance`, whatever the nameplates mode: its opacity (0: none).
  public static native func StandingSign(status: Int32, distance: Float) -> Float;
  // A V seated in a car, in our V's own car or `distance` from the camera:
  // no nameplate nor sign (its roof marker names it).
  public static native func SeatedPlateHidden(seated: Bool, inOurCar: Bool, distance: Float) -> Bool;
  // The world marker over a partner is not drawn: its nameplate shows, or it
  // is on foot, in the frame and near (nothing on a face).
  public static native func MarkerHidden(plate: Bool, seated: Bool, inFrame: Bool, distance: Float) -> Bool;
  // A world label writes its name before the distance (`text`, both): it fits
  // in the frame at `x` (0..1; -1 not known), and no edge holds it.
  public static native func LabelNamed(held: Bool, x: Float, text: String, aspect: Float, named: Bool) -> Bool;
  // Where a V's nameplate hangs: over its head, else over its feet.
  public static native func PlatePoint(feet: Vector4, head: Vector4, headKnown: Bool) -> Vector4;
  // A proxy dead in a seat with no death reaction from its owner: the seat's
  // death animation (1 slumped, 2 the driver fighting, 3 thrown: a ragdoll).
  // A material on a puppet's weapons, its hands' weapons then and now
  // (entity hashes, 0 none): 1 off the old right, 2 off the old left, 4 on
  // the new right, 8 on the new left.
  public static native func WeaponMaterialMoves(oldRight: Uint64, oldLeft: Uint64, right: Uint64, left: Uint64) -> Int32;
  public static native func SeatDeathType(bike: Bool, passengerSeat: Bool, driverSeat: Bool, fighting: Bool) -> Int32;
  // Our V's status effects that show on it (any order): true when the set
  // changed and goes out. Another player's set as last heard (sorted), and a
  // count that moves on every change of anyone's.
  public static native func SendStatusVisuals(records: array<TweakDBID>) -> Bool;
  public static native func StatusVisualsOf(player: Uint32) -> array<TweakDBID>;
  public static native func StatusChanges() -> Uint32;
}
