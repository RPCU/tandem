// The plugin's natives (plugin/src/natives.cpp). Keep the two in sync: a
// signature that differs from the C++ side fails at load.

public native struct TandemEvent {
  // 1 joined, 2 left, 3 session ended, 4 we are in the session, 5 a notice,
  // 6 the session shows us as `name` (another player has ours)
  native let kind: Int32;
  native let player: Uint32;
  native let name: String;
  // 0 unknown, 1 female, 2 male
  native let body: Int32;
}

public native struct TandemShot {
  native let player: Uint32;
  native let left: Bool;
  // gamedataFxAction: Shoot 16, SilencedShoot 17, MuzzleBrakeShoot 15
  native let effect: Int32;
}

// What kind of thing a record we send is, by the game's own enum names
// (TandemMods.ItemHint, VehicleHint, NpcHint): a game without the record
// shows a similar vanilla one (docs/architecture/mod-compat.md).
public native struct TandemRecordHint {
  // gamedataItemType ("Wea_Handgun"), gamedataVehicleType ("Car"), gamedataNPCType ("Human")
  native let type: CName;
  // gamedataItemCategory ("Weapon"); an NPC's gender ("Female")
  native let tag: CName;
  // a vehicle's seats
  native let size: Int32;
}

public native struct TandemNpcEvent {
  // 1 spawn, 2 gone, 3 hit (host), 4 health, 5 effect (host), 6 seat
  // (guest: it sits in player's vehicle in slot `appearance`; player 0: out)
  native let kind: Int32;
  native let npc: Uint32;
  native let record: TweakDBID;
  native let appearance: CName;
  // Where (plain floats: a 16-byte aligned field crashes the script VM).
  native let x: Float;
  native let y: Float;
  native let z: Float;
  // orientation quaternion
  native let i: Float;
  native let j: Float;
  native let k: Float;
  native let r: Float;
  // gone: 0 out of range, 1 dead
  native let reason: Int32;
  // 3 hit (host): who hit
  native let player: Uint32;
  // 3 hit: damage in health points; 4 health (guest): fraction 0..1
  native let amount: Float;
  // 3 hit: 1 weak spot, 2 critical, 4 melee, 8 lethal; 4 health: 1 the
  // owner's game cannot kill it now (immortal, invulnerable)
  native let flags: Int32;
  // 3 hit: its direction (x, y, z: where it landed)
  native let dx: Float;
  native let dy: Float;
  native let dz: Float;
  // 5 effect: who put it besides a V (flags: 4 an NPC, 8 a device, 16 a
  // vehicle: proto::kStrikeBy* >> 8): the NPC (0: one with no session id),
  // the device's entity or the vehicle's TrafficId. 1 spawn: `source` is the
  // variant of its look its owner draws it in (WantVariant).
  native let attacker: Uint32;
  native let source: Uint64;
}

// The co-op menu's view of the session (Coop.reds).
public native struct TandemStatus {
  // the chosen session: 0 off, 1 host, 2 join
  native let role: Int32;
  // 0 off, 1 starting, 2 connecting, 3 in the session, 4 retrying, 5 failed
  native let state: Int32;
  // join: the host's address
  native let address: String;
  native let port: Int32;
  native let you: Uint32;
  native let host: Uint32;
  native let players: Int32;
  // guest: to the host; -1 unknown
  native let pingMs: Int32;
  // why the last session ended, or failed
  native let detail: String;
  // chosen in the co-op menu (else tandem.ini)
  native let fromMenu: Bool;
  // join: the code ("K7Q-2M9"), "" by address
  native let joinCode: String;
  // join: a recent host's ID, joined by it; "" else
  native let hostId: String;
}

public native struct TandemPlayer {
  native let id: Uint32;
  native let name: String;
  // our link to them; -1: unknown, or ourselves
  native let pingMs: Int32;
  native let host: Bool;
  native let you: Bool;
}

// A host this game joined (recent.txt next to the plugin): by address, or by
// a join code.
public native struct TandemHost {
  // "" for a join code
  native let address: String;
  native let port: Int32;
  native let name: String;
  // its last join code ("K7Q-2M9"), "" by address
  native let code: String;
  // what campaigns.txt knows it by (CampaignNatives.reds)
  native let key: String;
  // its host ID on the relay, once it said it; "" else
  native let hostId: String;
}

public native struct TandemHackEvent {
  // 1 upload (host: a guest started one on our NPC), 2 upload state (guest),
  // 3 quickhack effect on a host NPC (guest), 4 an NPC hacks our V (guest),
  // 5 someone hacked the car we drive, 6 someone hacked a shared vehicle
  // (npc: its traffic id)
  native let kind: Int32;
  native let npc: Uint32;
  // the uploader, the effect's V, the hacker
  native let player: Uint32;
  // ObjectAction record; 3: the status effect record
  native let action: TweakDBID;
  // 2: 0 started, 1 done, 2 failed; 3: 1 applied, 0 removed; 5, 6: 0 brakes, 1 explode, 2 accelerate
  native let state: Int32;
  // 1: 1 traceable; 4: 1 reveal, 2 directional, 4 skip being hacked; 6: 1 ours to apply
  native let flags: Int32;
  // upload time; 5, 6: how long it lasts
  native let seconds: Float;
}

// Guest: one of the host's NPCs hit our V (Combat.reds).
// Guest: one of the host's NPCs fires at our V (Shots.reds): fired from
// its proxy here, at `factor`, `boost` times faster for `boostSeconds`
// first (it catches up with the host's timeline).
public native struct TandemShotAt {
  native let npc: Uint32;
  // the ranged attack asked for (none: the weapon's own), the NPC's weapon
  native let attack: TweakDBID;
  native let weapon: TweakDBID;
  // the AI's time-between-hits coefficient, its gamedataTriggerMode
  native let tbh: Float;
  native let trigger: Int32;
  native let factor: Float;
  native let boost: Float;
  native let boostSeconds: Float;
  // 1 a smart weapon's, 2 the AI tracks its target: a guided round
  native let flags: Int32;
}

// Host: a guest's game says a shot it simulated hit its V (Shots.reds).
public native struct TandemShotHit {
  native let player: Uint32;
  native let npc: Uint32;
  // where it landed, and its direction
  native let x: Float;
  native let y: Float;
  native let z: Float;
  native let dx: Float;
  native let dy: Float;
  native let dz: Float;
}

public native struct TandemPlayerHit {
  // the attacker as the host shares it (0: not shared)
  native let npc: Uint32;
  // damage per type, the attacker's side only
  native let physical: Float;
  native let thermal: Float;
  native let electric: Float;
  native let chemical: Float;
  // gamedataAttackType
  native let attackType: Int32;
  // 1 weak spot, 2 critical, 4 melee, 8 lethal
  native let flags: Int32;
  // the attacker's armour penetration, 0..1
  native let pierce: Float;
  // where it landed, and its direction (plain floats, as above)
  native let x: Float;
  native let y: Float;
  native let z: Float;
  native let dx: Float;
  native let dy: Float;
  native let dz: Float;
  // the attack record, and the NPC's weapon item record
  native let attack: TweakDBID;
  native let weapon: TweakDBID;
}
// Host: a guest's V made a noise, for our NPCs to hear (Stealth.reds).
public native struct TandemNoise {
  native let player: Uint32;
  // gamedataStimType
  native let stim: Int32;
  // 0: the stimulus's own radius
  native let radius: Float;
  native let propagation: Bool;
}

// An NPC's new speed in the time bubbles (Time.reds): 1 = normal again.
public native struct TandemTimeChange {
  native let npc: Uint32;
  native let factor: Float;
}

// How the others' time bubbles slow our game (Time.reds; 1: not): our whole
// world, or our V alone; whose bubble (0: nobody's).
public native struct TandemSlowing {
  native let world: Float;
  native let ourV: Float;
  native let by: Uint32;
}

// A host NPC's animation state (NpcAnims.reds).
public native struct TandemNpcAnim {
  native let npc: Uint32;
  // gamedataNPCHighLevelState, gamedataNPCUpperBodyState, gamedataNPCStanceState
  native let highLevel: Int32;
  native let upperBody: Int32;
  native let stance: Int32;
  // 1 weapon drawn, 2 in a workspot
  native let flags: Int32;
  native let weapon: TweakDBID;
  // a player id, or 0x10000 + an NPC id (0: nobody)
  native let target: Uint32;
  // the workspot resource's path hash, its tree entry, the animation playing
  native let workspot: Uint64;
  native let workspotEntry: Int32;
  native let workspotAnim: CName;
  // a boss's last AI event to its components, and its count (1-255; 0 none yet)
  native let aiEvent: CName;
  native let aiSeq: Int32;
}

public native struct TandemNpcShot {
  native let npc: Uint32;
  // gamedataFxAction: Shoot 16, SilencedShoot 17, EnterReload 5, ExitReload 11
  native let effect: Int32;
  // where it went (zero: unknown)
  native let x: Float;
  native let y: Float;
  native let z: Float;
}

// Grapples, takedowns, finishers and carried bodies (Takedowns.reds).
public native struct TandemNpcAction {
  // 1 a guest's request (host), 2 the host's answer (guest), 3 who holds an NPC, 4 a cue for us
  native let kind: Int32;
  native let npc: Uint32;
  // 1: who asks; 3: the holder (0: released); 4: us
  native let player: Uint32;
  // 1, 2: NpcActionKind (1 grab ... 10 dispose); 3: NpcHoldKind; 4: NpcCueKind
  native let action: Int32;
  native let name: CName;
  // the item: a TweakDB id (finisher: weapon) or an entity (dispose: container)
  native let record: TweakDBID;
  native let entity: EntityID;
  native let amount: Float;
  // throw: the impulse
  native let dx: Float;
  native let dy: Float;
  native let dz: Float;
  // 2: accepted, else why not (reason)
  native let accepted: Bool;
  native let reason: Int32;
}

public native struct TandemRegroup {
  // 1 an offer to come to `player`, 2 their answer to our offer
  native let kind: Int32;
  native let player: Uint32;
  native let offer: Uint32;
  // 0 fast travel, 1 asked, 2 story, 3 teleport
  native let reason: Int32;
  // The fast travel point `player` is at (invalid: none), its marker node's
  // hash (TandemNative.NodeRefOf; 0: none).
  native let point: TweakDBID;
  native let marker: Uint64;
  // Where `player` stands (plain floats: see TandemNpcEvent); yaw in radians.
  native let x: Float;
  native let y: Float;
  native let z: Float;
  native let yaw: Float;
  native let label: String;
  // 2: the answer
  native let accepted: Bool;
}

public native struct TandemBreachEvent {
  // 1 another player's breach for our game to apply, 2 the host's answer to ours
  native let kind: Int32;
  // 1: into the last TakeBreachEvents' daemons (BreachPrograms, BreachTraps)
  native let index: Int32;
  // 1: the breacher; 2: who breached it (granted: us)
  native let player: Uint32;
  // the access point (none: an NPC's own squad)
  native let entity: EntityID;
  // its persistent state's class
  native let cls: CName;
  // the NPC breached through the quickhack (0: none)
  native let npc: Uint32;
  // 1 remote (the quickhack), 2 lost, 4 granted: apply it
  native let flags: Int32;
  // 2: 0 granted, 1 breached already, 2 the record is full
  native let verdict: Int32;
}

// A won breach of ours the host has settled (Breach.reds).
public native struct TandemBreachDecision {
  native let hold: Int32;
  // granted (or nobody answered): the game pays it; else refused
  native let paid: Bool;
  // refused: who breached it first (0: the host's world had it so)
  native let player: Uint32;
  // false: nobody answered (the hold ran out, the session ended)
  native let answered: Bool;
}

public native struct TandemDeviceEvent {
  // 1 (guest) the host's word, 2 (host) a guest asks what it is, 3 (host) a
  // guest made it this, 4 (guest) the host sends its record again
  native let kind: Int32;
  native let entity: EntityID;
  // its persistent state's class
  native let cls: CName;
  // EDeviceStatus
  native let status: Int32;
  // the kDevice* state bits (Devices.reds)
  native let flags: Int32;
  // floor, station, security state (-1: none)
  native let value: Int32;
  // 1: who changed it last (0: the world); 2, 3: who asks
  native let player: Uint32;
  // 1: a record to set, not a change to play
  native let quiet: Bool;
}

public native struct TandemLootEvent {
  // 1 a stack of a shared world item, 2 a stack taken, 3 an important item
  // another player got, 4 (guest) one on the host's corpse of NPC `id`
  native let kind: Int32;
  native let id: Uint32;
  // 1: the dropper; 2: who has it (0: nobody, it was gone)
  native let player: Uint32;
  // 1: the dropper's own number for it
  native let token: Uint32;
  native let stack: Int32;
  // 1: how many stacks the item has
  native let stacks: Int32;
  native let record: TweakDBID;
  native let seed: Uint32;
  // 1: 0 when already taken
  native let quantity: Int32;
  // 1: where it lies
  native let x: Float;
  native let y: Float;
  native let z: Float;
  // 1: the vending machine that dropped it (none: a V's bag)
  native let machine: EntityID;
}

// Down and out: someone reviving our V (Revive.reds).
public native struct TandemReviveEvent {
  // the reviver
  native let player: Uint32;
  // 0 start, 1 cancel, 2 done
  native let step: Int32;
}

public native class TandemNative extends IScriptable {
  public static native func IsConfigured() -> Bool
  public static native func IsStarted() -> Bool
  public static native func Start(body: Int32)
  public static native func Stop()
  public static native func StartHost(port: Int32) -> Bool
  public static native func Join(address: String, port: Int32) -> Bool
  public static native func ParseAddress(text: String) -> TandemHost
  public static native func AddressProblem(text: String) -> String
  public static native func Leave()
  // The co-op menu's join arrives beside the host at the first welcome
  // (Travel.reds): chosen after Join / JoinByCode, read, taken once.
  public static native func ChooseArrival()
  public static native func Arriving() -> Bool
  public static native func TakeArrival() -> Bool
  public static native func ResetChoice()
  // A guest in the host's world whose line is lost waits for it in place:
  // seconds left (0: not waiting), and the host's name.
  public static native func WaitingLeft() -> Float
  public static native func Waiting() -> Bool
  // Our V is down or out through it: 20 s from the loss at most.
  public static native func WaitingDown() -> Void
  public static native func WaitingFor() -> String
  public static native func SessionStatus() -> TandemStatus
  public static native func SessionPlayers() -> array<TandemPlayer>
  public static native func RecentHosts() -> array<TandemHost>
  // What campaigns.txt knows the host of a menu target by (a join code as
  // typed, or "address:port"; "" none: hosts::KeyOfTarget).
  public static native func HostKeyOf(target: String) -> String
  public static native func LocalAddresses() -> array<String>
  public static native func DefaultPort() -> Int32
  // Phantom Liberty as the game says (TandemCoop.ReportExpansion): 1 enabled,
  // 2 owned but not installed or not enabled, 3 not owned.
  public static native func SetExpansion(state: Int32)
  // Why co-op is off (the game's version, a missing or old mod; empty: it
  // is not), what differs from the other players' games, and the bug report
  // zip (its path from the game's folder; "": not written, see the log).
  public static native func CompatProblems() -> array<String>
  public static native func CompatWarnings() -> array<String>
  public static native func WriteReport() -> String
  // The recorder (tandem.ini recorder = on): independent of the session.
  public static native func RecorderOn() -> Bool
  public static native func Recording() -> Bool
  public static native func RecorderPose() -> Bool
  public static native func RecorderStreams() -> Uint32
  public static native func RecorderStart(body: Int32)
  public static native func RecorderLeft()
  public static native func RecorderTick(begin: Bool)
  public static native func RecorderCut()
  public static native func RecorderSet(on: Bool)
  public static native func Setting(key: String) -> String
  public static native func SetSetting(key: String, value: String) -> Bool
  public static native func NameToAsk() -> Bool
  public static native func NameAsked(asked: Bool)
  public static native func NameProblem(typed: String) -> String
  public static native func RecorderStatus() -> String
  // The observer (tandem.ini observer = on): the story trail's district
  // (game thread), and cmd observer [status | capture [REASON] | summary].
  public static native func ObserverOn() -> Bool
  public static native func ObserveDistrict(name: String)
  public static native func ObserverCommand(text: String)
  public static native func SendLocalState(position: Vector4, orientation: Quaternion, velocity: Vector4, locomotion: Int32, flags: Int32)
  public static native func TakeEvents() -> array<TandemEvent>
  public static native func RegisterPuppet(player: Uint32, id: EntityID)
  public static native func UnregisterPuppet(player: Uint32)
  public static native func PuppetRoom() -> Int32
  public static native func WantsController(player: Uint32) -> Bool
  public static native func AttachController(player: Uint32, entity: ref<Entity>) -> Bool
  // Whose movement controller is on this body: 0 none, 1 ours, 2 + the type of
  // the game's.
  public static native func BodyDriver(entity: ref<Entity>) -> Int32
  public static native func RemotePosition(player: Uint32) -> Vector4
  public static native func RemoteYaw(player: Uint32) -> Float
  public static native func RemoteSpeed(player: Uint32) -> Float
  public static native func RemoteStance(player: Uint32) -> Int32
  public static native func TakeSnap(player: Uint32) -> Bool
  public static native func RemotePlacement(player: Uint32) -> Int32
  public static native func SceneAnimationSeen() -> Void
  public static native func SceneAnimation() -> Bool
  public static native func SeatMoving(player: Uint32, moving: Bool) -> Void
  // Host clock of the newest pose heard of that player (0: none).
  public static native func RemotePoseUs(player: Uint32) -> Uint64
  public static native func PuppetRecord(body: Int32) -> String
  public static native func IsProbe() -> Bool
  public static native func ClipLengths(entity: ref<Entity>) -> String
  public static native func ApplyLook(entity: ref<Entity>, state: ref<gameuiICharacterCustomizationState>, male: Bool) -> Int32
  public static native func TakeCommand() -> String
  // Engine access (plugin/src/engine/access.hpp): whether one feature
  // ("puppet movement", "looks", "quest freeze"...) is on in this game, the
  // features that are off ("" when none), and the startup line (cmd engine).
  public static native func EngineOn(feature: String) -> Bool
  public static native func EngineOff() -> String
  public static native func EngineReport() -> String
  public static native func MarkThirdPerson(entity: ref<Entity>) -> Bool
  // A proxy's body given its owner's NPC's rarity (gamedataNPCRarity, 9
  // none; plugin/src/engine/rarity.hpp): -1 not done, 0 it had it, 1 set,
  // 2 set and that rarity's modifiers put on it (its body had none).
  public static native func SetNpcRarity(entity: ref<Entity>, rarity: Int32) -> Int32
  public static native func IsMirror() -> Bool
  public static native func MirrorPlayerTo(entity: ref<Entity>)
  public static native func ClearMirrors()
  public static native func PoseProbe(entity: ref<Entity>)
  public static native func PoseScan(entity: ref<Entity>)
  public static native func PoseTree(entity: ref<Entity>)
  public static native func PoseBones(entity: ref<Entity>)
  public static native func PoseMark(entity: ref<Entity>, diff: Bool)
  public static native func PoseHook() -> Bool
  public static native func PoseWatch(entity: ref<Entity>, label: String, depth: Int32)
  public static native func PoseCopy(source: ref<Entity>, target: ref<Entity>)
  public static native func PoseReport()
  public static native func SendNpcSpawn(npc: Uint32, record: TweakDBID, appearance: CName, position: Vector4, orientation: Quaternion, hint: TandemRecordHint, entity: EntityID)
  // A copy just asked for under this id: built in this variant of its look (its
  // owner's: a spawn's `source`, TandemSyncNpc.variant; 0: any).
  public static native func WantVariant(entity: EntityID, variant: Uint64)
  // The variant of its look this body was built in (its look's own name:
  // drawn as itself; 0: not known).
  public static native func LookVariant(entity: EntityID) -> Uint64
  public static native func LookVariantsReport()
  public static native func SendNpcStates(npcs: array<Uint32>, positions: array<Vector4>, orientations: array<Quaternion>, detected: array<Int32>)
  public static native func SendNearNpcStates(npcs: array<Uint32>, positions: array<Vector4>, orientations: array<Quaternion>, detected: array<Int32>)
  public static native func SendNpcGone(npc: Uint32, reason: Int32, killer: Uint32, flags: Int32)
  public static native func SendNpcHealth(npc: Uint32, health: Float, flags: Int32)
  public static native func SendNpcHit(npc: Uint32, damage: Float, flags: Int32, position: Vector4, direction: Vector4)
  // by: 0 our V's, else proto::kStrikeBy* bits (1024 our NPC attacker,
  // 2048 our device source, 4096 our vehicle source).
  public static native func SendNpcEffect(npc: Uint32, effects: array<TweakDBID>, by: Int32, attacker: Uint32, source: Uint64)
  public static native func SendPlayerHit(player: Uint32, npc: Uint32, physical: Float, thermal: Float, electric: Float, chemical: Float, attackType: Int32, flags: Int32, pierce: Float, position: Vector4, direction: Vector4, attack: TweakDBID, weapon: TweakDBID)
  public static native func TakePlayerHits() -> array<TandemPlayerHit>
  public static native func SendShotAt(player: Uint32, npc: Uint32, attack: TweakDBID, weapon: TweakDBID, tbh: Float, trigger: Int32, factor: Float, flags: Int32)
  public static native func TakeShotsAt() -> array<TandemShotAt>
  public static native func SendShotHit(npc: Uint32, position: Vector4, direction: Vector4)
  public static native func TakeShotHits() -> array<TandemShotHit>
  public static native func NpcDetected(npc: Uint32) -> Int32
  public static native func NpcsDetectingUs() -> Int32
  // Whether our V's own count of who hunts it outlives its death (the entity
  // given, from now on; none: as the engine has it, false).
  public static native func KeepHunterCount(v: EntityID) -> Bool
  public static native func NpcAwareness(npc: Uint32) -> Float
  public static native func SendNpcAwareness(npcs: array<Uint32>, players: array<Uint32>, levels: array<Float>)
  public static native func SendStealth(flags: Int32, visibility: Float, camo: TweakDBID)
  public static native func RemoteStealthChanges(player: Uint32) -> Int32
  public static native func RemoteStealthFlags(player: Uint32) -> Int32
  public static native func RemoteStealthVisibility(player: Uint32) -> Float
  public static native func RemoteStealthCamo(player: Uint32) -> TweakDBID
  public static native func SendNoise(stim: Int32, radius: Float, propagation: Bool)
  public static native func TakeNoises() -> array<TandemNoise>
  public static native func TakeNpcEvents() -> array<TandemNpcEvent>
  public static native func SendNpcHack(npc: Uint32, action: TweakDBID, seconds: Float, flags: Int32)
  public static native func SendNpcHackState(npc: Uint32, player: Uint32, action: TweakDBID, step: Int32, seconds: Float)
  public static native func SendNpcStatus(npc: Uint32, player: Uint32, effect: TweakDBID, applied: Bool)
  public static native func SendPlayerHack(player: Uint32, npc: Uint32, action: TweakDBID, flags: Int32)
  public static native func SendVehicleHack(driver: Uint32, hack: Int32, seconds: Float)
  public static native func SendTrafficHack(id: Uint32, hack: Int32, seconds: Float)
  public static native func TakeHackEvents() -> array<TandemHackEvent>
  public static native func NpcPuppetId(npc: Uint32) -> Uint32
  public static native func NextDropToken() -> Uint32
  public static native func SendWorldItem(token: Uint32, position: Vector4, records: array<TweakDBID>, seeds: array<Uint32>, quantities: array<Int32>, machine: EntityID)
  public static native func TakeWorldItem(id: Uint32, stack: Int32)
  public static native func TakeLootEvents() -> array<TandemLootEvent>
  public static native func SendSharedItem(kind: Int32, npc: Uint32, record: TweakDBID, seed: Uint32, quantity: Int32)
  // Devices (Devices.reds): what one of ours is now (host; by: the player
  // whose request made it so), what our V made one (guest), one that came
  // into our world (guest), and what the session says of them.
  public static native func EntityHex(entity: EntityID) -> String
  public static native func ReportDevice(entity: EntityID, cls: CName, status: Int32, flags: Int32, value: Int32, by: Uint32)
  public static native func UseDevice(entity: EntityID, cls: CName, status: Int32, flags: Int32, value: Int32)
  public static native func AskDevice(entity: EntityID, cls: CName, status: Int32, flags: Int32, value: Int32)
  public static native func TakeDeviceEvents() -> array<TandemDeviceEvent>
  // Breach Protocol (Breach.reds): our V's breach (npc: through the
  // quickhack, 0: a network; player: host only, the breacher of an NPC our
  // game resolved to its network, 0: ours), and what the session says.
  public static native func SendBreach(entity: EntityID, cls: CName, npc: Uint32, programs: array<TweakDBID>, traps: array<TweakDBID>, flags: Int32, player: Uint32)
  public static native func TakeBreachEvents() -> array<TandemBreachEvent>
  public static native func BreachPrograms(index: Int32) -> array<TweakDBID>
  public static native func BreachTraps(index: Int32) -> array<TweakDBID>
  // A won breach of ours (hold: one per minigame) waits for the host's word
  // on this network or NPC; the holds settled since the last call (by the
  // host's answers, its silence, or the session's end: inSession false).
  public static native func HoldBreach(hold: Int32, entity: EntityID, cls: CName, npc: Uint32)
  public static native func TakeBreachDecisions(inSession: Bool) -> array<TandemBreachDecision>
  public static native func You() -> Uint32
  public static native func SendVitals(life: Int32, flags: Int32)
  public static native func OtherPlayers() -> array<Uint32>
  public static native func LivesChanges() -> Int32
  public static native func RemoteLife(player: Uint32) -> Int32
  public static native func RemoteVitalsFlags(player: Uint32) -> Int32
  public static native func SendRevive(target: Uint32, step: Int32)
  public static native func TakeRevives() -> array<TandemReviveEvent>
  public static native func SessionLosses() -> Int32
  public static native func SendNpcAnim(npc: Uint32, highLevel: Int32, upperBody: Int32, stance: Int32, flags: Int32, weapon: TweakDBID, target: Uint32, workspot: Uint64, workspotEntry: Int32, workspotAnim: CName, aiEvent: CName, aiSeq: Int32)
  public static native func SendNpcShot(npc: Uint32, effect: Int32, target: Vector4)
  public static native func TakeNpcAnims() -> array<TandemNpcAnim>
  public static native func TakeNpcShots() -> array<TandemNpcShot>
  public static native func SetResourcePath(object: ref<IScriptable>, property: CName, path: Uint64) -> Bool
  public static native func SendVehicleRadio(on: Bool, station: Int32, track: CName, trackStarted: Bool, songMs: Int32)
  public static native func RemoteRadioChanges(player: Uint32) -> Int32
  public static native func RemoteRadioOn(player: Uint32) -> Bool
  public static native func RemoteRadioStation(player: Uint32) -> Int32
  public static native func RemoteRadioTrack(player: Uint32) -> CName
  public static native func RemoteRadioTrackAge(player: Uint32) -> Float
  public static native func RadioSongMs(car: ref<Entity>) -> Int32
  public static native func RadioSongWhy(car: ref<Entity>) -> String
  public static native func SeekRadioSong(car: ref<Entity>, ms: Int32) -> Bool
  public static native func RadioSongsKnown() -> Bool
  public static native func RadioSongEvent(track: CName) -> CName
  public static native func RadioSongName(track: CName) -> String
  public static native func SendNpcAction(npc: Uint32, kind: Int32, name: CName, record: TweakDBID, entity: EntityID, amount: Float, direction: Vector4)
  public static native func SendNpcActionReply(player: Uint32, npc: Uint32, kind: Int32, accepted: Bool, reason: Int32)
  public static native func SendNpcHold(npc: Uint32, player: Uint32, how: Int32, name: CName)
  public static native func SendNpcCue(npc: Uint32, player: Uint32, cue: Int32)
  public static native func TakeNpcActions() -> array<TandemNpcAction>
  public static native func HoldPuppet(player: Uint32, hold: Bool)
  public static native func KeepPuppetController(player: Uint32, keep: Bool)
  public static native func IsHost() -> Bool
  public static native func SendWorld(gameTimeSeconds: Int32, weather: CName, paused: Bool, weatherSystem: ref<IScriptable>)
  public static native func FollowRainWetness(weatherSystem: ref<IScriptable>) -> Int32
  public static native func HostWorldChanges() -> Int32
  public static native func HostGameTime() -> Int32
  public static native func HostWeather() -> CName
  // About our sky: 0 leave it, 1 lay the host's, 2 the same, another mod
  // having changed ours (core weather::FollowHost).
  public static native func FollowHostWeather(weatherSystem: ref<IScriptable>, same: Bool, fresh: Bool, first: Bool, hostChanged: Bool, sinceSet: Float) -> Int32
  // The host's sky put here as it stands, in the middle of its change if it
  // is in one (false: the engine's feature is off, or a state we have not).
  public static native func LayHostWeather(weatherSystem: ref<IScriptable>) -> Bool
  // (test) Our sky: "TO PERCENT FROM SECONDS" ("none": not readable).
  public static native func SkySays(weatherSystem: ref<IScriptable>) -> String
  public static native func SendPaused(paused: Bool)
  public static native func PausedPlayers() -> array<Uint32>
  public static native func PausedChanges() -> Int32
  // The other players nothing comes from now (Endpoint::SilentPlayers): their
  // connection gives no sign for 3 s, not a menu, a pause or a loading screen.
  public static native func SilentPlayers() -> array<Uint32>
  public static native func PhysicsBacklog() -> Int32
  public static native func PhysicsBacklogLimit() -> Int32
  public static native func PlayerName(player: Uint32) -> String
  public static native func SendTimeEffect(abilities: Int32, scale: Float)
  public static native func TimeChanges() -> Int32
  public static native func TimePlayers() -> array<Uint32>
  public static native func TimeAbilities(player: Uint32) -> Int32
  public static native func TimeScale(player: Uint32) -> Float
  public static native func UpdateTimeBubbles(owners: array<Uint32>, scales: array<Float>, ownerPositions: array<Vector4>, npcs: array<Uint32>, npcPositions: array<Vector4>) -> array<TandemTimeChange>
  public static native func ClearTimeBubbles() -> array<TandemTimeChange>
  public static native func TimeFactorOf(npc: Uint32) -> Float
  public static native func TimeBubbleMembers(player: Uint32) -> Int32
  public static native func TimeBubbleScale(abilities: Int32, scale: Float) -> Float
  // A slow motion none of the reasons we follow explains (another mod's):
  // the world speed to share as a bubble, else 1 (core's TimeBubbles::UnexplainedSlow).
  public static native func TimeUnexplainedSlow(global: Float, explained: Float, isLocal: Bool) -> Float
  public static native func TimeCoveredSlow(unexplained: Float, shared: Float) -> Float
  // The Vs of `owners` whose bubble still holds: their game heard within a
  // second (core's BubbleWatch; `step`: real seconds since the last ask,
  // `away`: that V dead, downed or in another world); those given up since
  // the last call: nothing heard of their V, or no sign of life of their slow
  // motion (its end never said).
  public static native func TimeLive(step: Float, owners: array<Uint32>, away: array<Bool>) -> array<Uint32>
  public static native func TimeGoneQuiet() -> array<Uint32>
  public static native func TimeUnsaid() -> array<Uint32>
  // How the others' bubbles slow us (core's TimeBubbles::SlowFor).
  public static native func TimeSlowing(player: Uint32, own: Float, position: Vector4, owners: array<Uint32>, abilities: array<Int32>, scales: array<Float>, ownerPositions: array<Vector4>, inside: Bool, mounted: Bool, apart: Bool, worldKept: Bool) -> TandemSlowing
  public static native func IsTimeHostFull() -> Bool
  public static native func SendSeat(vehicle: TweakDBID, seat: CName, owner: Uint32, hint: TandemRecordHint)
  public static native func SendVehicle(position: Vector4, orientation: Quaternion, velocity: Vector4)
  // A summoned car (Summons.reds, docs/architecture/garage.md 1a): ours,
  // said when it changes (vehicle none: no car out; flags 1 while it drives
  // on its own); a partner's as the session last said it (changes 0: never;
  // a vanilla stand-in for a record we lack; W 0: no car out).
  public static native func SendOwnCar(vehicle: TweakDBID, flags: Int32, position: Vector4, orientation: Quaternion, hint: TandemRecordHint)
  public static native func RemoteOwnCarChanges(player: Uint32) -> Int32
  public static native func RemoteOwnCarVehicle(player: Uint32) -> TweakDBID
  public static native func RemoteOwnCarFlags(player: Uint32) -> Int32
  public static native func RemoteOwnCarPosition(player: Uint32) -> Vector4
  public static native func RemoteOwnCarOrientation(player: Uint32) -> Quaternion
  public static native func RemoteSeatChanges(player: Uint32) -> Int32
  public static native func RemoteSeatVehicle(player: Uint32) -> TweakDBID
  public static native func RemoteSeatSlot(player: Uint32) -> CName
  public static native func RemoteSeatOwner(player: Uint32) -> Uint32
  public static native func RemoteVehiclePosition(player: Uint32) -> Vector4
  public static native func RemoteVehicleOrientation(player: Uint32) -> Quaternion
  // The speed its newest state says (m/s; its car's, not the copy's); -1
  // when there is none.
  public static native func RemoteVehicleWorldRate(player: Uint32) -> Float
  public static native func RemoteVehicleSpeed(player: Uint32) -> Float
  // Rides (Transit.reds): kind 0 none, 1 metro, 2 ride, 3 scene, 4 along; flags 1
  // skipping, 2 seats for partners; stations are ENcartStations (0 unknown).
  public static native func SendTransit(kind: Int32, flags: Int32, at: Int32, next: Int32, vehicle: EntityID, seat: CName, carrier: Uint32)
  public static native func RemoteTransitChanges(player: Uint32) -> Int32
  public static native func RemoteTransitKind(player: Uint32) -> Int32
  public static native func RemoteTransitFlags(player: Uint32) -> Int32
  public static native func RemoteTransitAt(player: Uint32) -> Int32
  public static native func RemoteTransitNext(player: Uint32) -> Int32
  public static native func RemoteTransitVehicle(player: Uint32) -> EntityID
  public static native func RemoteTransitSeat(player: Uint32) -> CName
  public static native func RemoteTransitCarrier(player: Uint32) -> Uint32
  // Host: our NPC sits in a player's vehicle (owner 0: got out).
  public static native func SendNpcSeat(npc: Uint32, owner: Uint32, seat: CName)
  public static native func SendHeld(right: TweakDBID, left: TweakDBID, rightHint: TandemRecordHint, leftHint: TandemRecordHint)
  public static native func SendShot(left: Bool, effect: Int32)
  public static native func RemoteHeldChanges(player: Uint32) -> Int32
  public static native func RemoteHeld(player: Uint32, left: Bool) -> TweakDBID
  public static native func TakeShots() -> array<TandemShot>
  // voiceMale: the voice tone chosen at the V's creation (the state's brain
  // gender), sent with the look; arms: the arms group of the arm cyberware
  // worn (TandemArms.Ours); the colours: its style's (TandemArmColours.Ours).
  public static native func SubmitAppearance(state: ref<gameuiICharacterCustomizationState>, male: Bool, voiceMale: Bool, arms: String, element: String, firstColour: Int32, secondColour: Int32, items: array<TweakDBID>, hints: array<TandemRecordHint>) -> Int32
  public static native func RemoteAppearanceChanges(player: Uint32) -> Int32
  public static native func RemoteItems(player: Uint32) -> array<TweakDBID>
  // The keys scheduled (0: what it wears already), -1 none or failed, -2 it
  // wears another look: nothing scheduled, its body is to be built again, -3
  // its pieces still load: nothing yet, ask again on the next tick.
  public static native func ApplyRemoteLook(entity: ref<Entity>, player: Uint32) -> Int32
  // What this puppet is still to be given of its player's shape (its face,
  // breast size, long nails): a region, then its target, each in turn; None:
  // the default again. Taken: worn from now on.
  public static native func TakeShape(entity: ref<Entity>, player: Uint32, chestCovered: Bool) -> array<CName>
  // A stand-in look of that body (1 female, 2 male) when a player's own is
  // missing or failed: the last real one seen (-1: none yet).
  public static native func ApplyStandInLook(entity: ref<Entity>, body: Int32) -> Int32
  // How many body keys the player's latest look has (0: none).
  public static native func RemoteLookKeys(player: Uint32) -> Int32
  // The voice a player's V speaks with: 1 female, 2 male, 0 not known (its
  // look's voice tone, else its look's body, else body, its body in the
  // session: lipsync::SpeakingVoice).
  public static native func RemoteVoice(player: Uint32, body: Int32) -> Int32
  public static native func PoseSource(entity: ref<Entity>)
  public static native func PoseBind(player: Uint32, entity: ref<Entity>)
  public static native func PoseLoop(player: Uint32)
  public static native func PoseStreamReport()
  public static native func PoseSeatedHips(mode: Int32)
  // A woman's feet on her puppet, raised in a shoe or flat (`shod`), never
  // both. The keys put on, 0 nothing to change, -1 failed, -2 busy: ask again.
  public static native func WearFeet(entity: ref<Entity>, player: Uint32, shod: Bool) -> Int32
  // Whether this puppet took nothing of our V's look as its body started: all
  // it wears is ours to put on, its drawn arms too (DrawArms).
  public static native func HasOwnLook(entity: ref<Entity>) -> Bool
  // (tests) A body's parts that hang from no other, which the engine has room
  // for 192 of (the plugin's engine/partsguard.hpp): how many (-1: not known),
  // and their names, each once with how often.
  public static native func LooseParts(entity: ref<Entity>) -> Int32
  public static native func LoosePartNames(entity: ref<Entity>) -> String
  // (tests) How many of them the guard hands over at once (0: its own number).
  public static native func TestPartsStretch(most: Int32) -> Void
  // The arm cyberware drawn in a puppet's hand (arms: 0 none, 1 mantis
  // blades, 2 gorilla arms, 3 monowire, 4 launcher): its meshes on the body,
  // in its player's own skin and style. The keys put on, 0 nothing to change,
  // -1 none, -2 busy: ask again.
  public static native func DrawArms(entity: ref<Entity>, player: Uint32, arms: Int32, male: Bool) -> Int32
  // The colours of styled arms, one pair a scene (TandemArmColours alone): 0
  // as they are, 1 a partner's to put on (ArmColour, 0xRRGGBB, of
  // ArmColoursWhose), 2 our own V's again. `there`: the partners with a body.
  public static native func ArmColoursStep(ours: Bool, gameSet: Bool, there: array<Uint32>) -> Int32
  public static native func ArmColour(second: Bool) -> Int32
  public static native func ArmColoursWhose() -> Uint32
  // The appearance this mesh component is to be changed to for a brand's plates
  // to be in this player's own two colours; n"tandem_tint_waits": their picture
  // is being made, ask again; None: nothing to change (no plates, or they are).
  public static native func ArmTint(component: ref<IComponent>, player: Uint32) -> CName
  // (tests) false: a partner's plates left as they are from now on.
  public static native func TestArmTint(on: Bool) -> Void
  // This player's puppet holds mantis blades (`entity`: its body, or the
  // item): put out while their own graph has them folded. True: found on it;
  // null: let go.
  public static native func PoseBlades(player: Uint32, entity: ref<Entity>) -> Bool
  // This player's gorilla arms (`entity`: the item, or its body): their
  // forearms small enough for the sleeves `body` wears down to its wrists, as
  // they are under any other. True: found on it; null: let go.
  public static native func PoseSleeves(player: Uint32, entity: ref<Entity>, body: ref<Entity>, male: Bool) -> Bool
  // Our V has its launcher out and its right hand empty: that arm, which
  // the game leaves straight out to the side, is sent hanging.
  public static native func PoseLauncher(drawn: Bool)
  // Our V on a holocall (TandemEyes.HoldCall): whether it is sent with its hand
  // at its ear, by what else it does; `movement`: TandemMovement.Flags.
  public static native func PoseCall(call: Bool, movement: Int32, speed: Float, hands: Bool, combat: Bool, mounted: Bool, tier: Int32, up: Bool, was: Bool) -> Bool
  public static native func VehicleSmoothing(on: Bool)
  public static native func SendRegroup(to: Uint32, reason: Int32, point: TweakDBID, marker: NodeRef, position: Vector4, orientation: Quaternion, label: String) -> Uint32
  // Host: our V taken far with no travel of ours: kept, offered to the
  // others as our loading screen shows (core's travel::TakenFar); it has
  // stood a second there: offer it now?; explained after all.
  public static native func TakenFar(position: Vector4, orientation: Quaternion) -> Void
  public static native func TakenFarStands(position: Vector4) -> Bool
  public static native func TakenFarClear() -> Void
  // A guest: the host was taken (core's travel::GoesAlong): 0 offered as
  // any, 1 along at once, 2 once its loading screen is over, 3 a gate our
  // story keeps closed between: offered.
  public static native func GoesAlong(taken: Bool, grouped: Bool, beside: Float, gateBetween: Bool, gateMayLie: Bool, hostLoads: Bool, locked: Bool) -> Int32
  // A join our player chooses (core's travel::HowToJoin): 0 beside them,
  // held 1 they fight, 2 the police are after them, 3 too soon after our last
  // (`since` seconds, under 0: none), 4 to our point near them (they are
  // past guards), 5 no such point: on foot. JoinAgainIn: seconds left of 3.
  public static native func HowToJoin(fights: Bool, hunted: Bool, guarded: Bool, lockedIn: Bool, since: Float, pointToThem: Float, usToThem: Float) -> Int32
  public static native func JoinAgainIn(since: Float) -> Int32
  public static native func SendRegroupAnswer(to: Uint32, offer: Uint32, accepted: Bool)
  public static native func TakeRegroups() -> array<TandemRegroup>
  public static native func NodeRefHash(node: NodeRef) -> Uint64
  public static native func NodeRefOf(hash: Uint64) -> NodeRef
  public static native func Log(text: String)
  public static native func LogDebug(text: String)
  // The thread probe (plugin/src/threads.hpp; docs/architecture/testing.md).
  // TandemSystem.OnTick begins and ends (its thread: the game thread).
  public static native func ScriptTickBegin()
  public static native func ScriptTickEnd()
  // Any thread: are we on the game thread (the last script tick's)?
  public static native func OnGameThread() -> Bool
  // Any thread, the first statement of a hook tools/scripts-threads.known
  // lists (n"File.Class.Method"): counted (beside the tick, inside it,
  // between ticks), and logged the first time it runs beside the tick.
  public static native func HookRan(name: CName)
  // tools/game.sh cmd threads, and a session's end: the hooks seen so far.
  public static native func ThreadsReport()
  // (test) One more record for the record watch (a test game's counts of
  // TweakDB records): 1 added, 0 watched already, -1 the list full.
  public static native func WatchRecord(record: TweakDBID) -> Int32
  // Any thread: the game's loading screen shows (Loading.reds): the
  // watchdog and the observer take it as a pause.
  public static native func LoadingSign()
  // Our time skip applied (Activities.reds MoveClock): the engine's frames
  // that stop behind its world's rebuild are held, not a stall.
  public static native func SkipSign()
  public static native func PerfMark(section: Int32)
  // Microseconds since this tick began (0: none running): a frame's budget.
  public static native func PerfTickUs() -> Float
  // A count for this tick (perf.hpp TickNote: 0 admitted, 1 attached, 2
  // around, 3 tried, 4 scaled, 5 sampled, 6 listed, 7 known, 8 sliced, 9
  // urgent, 10 read whole, 11 the round's frame: 1 its first, 2 its NPCs',
  // 3 and its end), named on a slow tick's line (test games).
  public static native func PerfNote(note: Int32, value: Int32)
  public static native func PerfReport()
  public static native func InReach(player: Uint32, npc: Uint32, puppetAt: Vector4, npcAt: Vector4, limit: Float) -> Bool
  // Invites through tandem-relay: the host's join code ("K7Q-2M9", "" none
  // yet or no relay), the relay link's state ("" no relay, "connecting",
  // "ready", else the problem), and joining by a typed code (false: not a
  // code, or no relay in tandem.ini; starts now, or with the next game).
  public static native func RelayCode() -> String
  public static native func RelayStatus() -> String
  // The system's clipboard, for join codes alone: ours put there
  // (CodeCopied reads back: 1 it is, 0 another program holds it, -1 not known
  // yet: the plugin does it on a thread of its own); one a friend sent, when it
  // holds that and nothing else ("K7Q-2M9"; "" otherwise: nothing of it is
  // told). Asked only while the Join list is open.
  public static native func CopyCode(code: String) -> Void
  public static native func CodeCopied() -> Int32
  public static native func CopiedCode() -> String
  // The host's code is its kept one (the same next session); another code
  // now (false: not hosting through a relay); the connection check
  // ("direct": direct connections likely, "relay": relay only, "" not
  // known); the direct paths up (host: its guests'; guest: 0 or 1).
  public static native func RelayCodeKept() -> Bool
  public static native func RelayNewCode() -> Bool
  public static native func RelayCheck() -> String
  public static native func RelayDirect() -> Int32
  // A join code asked of the relay before anything loads for it; CodeState
  // reads it back: 0 no session has it, 1 one does, 2 no answer, -1 not
  // answered yet.
  public static native func CheckCode(code: String) -> Void
  public static native func CodeState(code: String) -> Int32
  public static native func JoinByCode(code: String) -> Bool
  // Join a recent host by its ID (TandemHost.hostId) through tandem.ini's
  // relay, with no code (false: no relay, or not an ID).
  public static native func JoinByHost(id: String) -> Bool
  // The Join list asks the relay about its recent hosts (on the plugin's
  // own thread); HostPresenceOf reads each back: 0 offline, 1 online but not
  // open to a join by its ID, 2 joinable, -1 not known.
  public static native func QueryPresence()
  public static native func HostPresenceOf(id: String) -> Int32
  // A recent host joined by address alone, probed as the Join list opened
  // (QueryPresence): 1 it answers, 0 it does not, -1 not probed yet.
  public static native func AddressReachable(address: String, port: Int32) -> Int32
  // Probe an address now (typed in the main menu): AddressReachable reads
  // it back, -1 until it answered or timed out (1.5 s).
  public static native func ProbeAddress(address: String, port: Int32)
  public static native func RecordStart(name: String) -> Bool
  public static native func RecordStop()
  public static native func IsJoinCode(text: String) -> Bool
}
