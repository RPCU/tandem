// The streaming queue's natives (plugin/src/streaming_natives.cpp). Keep the
// two in sync: tools/check-natives.py checks them with Natives.reds.
//
// The wraps of per-entity callbacks (Device and VehicleObject attach and
// detach, a device state's Notify, loot appearing) may run on job threads
// while the world streams in: they only queue the entity here, and their
// systems take the queue on the game thread's tick (docs/architecture/devices.md).

// One entity that came (attached), went (!attached) or was touched (cls: its
// persistent state's class, devices touched only).
public native struct TandemStreamed {
  native let entity: EntityID;
  native let cls: CName;
  native let attached: Bool;
}

// Something that happened at a place, to an entity or between two (a piece
// of the world breaking, a device's shot).
public native struct TandemStreamedPoint {
  native let entity: EntityID;
  native let other: EntityID;
  native let name: CName;
  native let x: Float;
  native let y: Float;
  native let z: Float;
  native let value: Int32;
}

// An object a hook hands to the tick, with two numbers (TandemObjectKind).
public native struct TandemQueuedObject {
  native let object: ref<IScriptable>;
  native let a: Float;
  native let b: Float;
}

public native class TandemStreaming extends IScriptable {
  // From any thread: append to `kind`'s queue (TandemStreamKind).
  public static native func QueueStreamed(kind: Int32, entity: EntityID, cls: CName, attached: Bool)
  // Game thread: everything queued of `kind` since the last call, in order.
  public static native func TakeStreamed(kind: Int32) -> array<TandemStreamed>
  // The same for what happened at a place (TandemPointKind).
  public static native func QueuePoint(kind: Int32, entity: EntityID, other: EntityID, name: CName, position: Vector4, value: Int32)
  public static native func TakePoints(kind: Int32) -> array<TandemStreamedPoint>
  // The same for objects (TandemObjectKind), held until taken.
  public static native func QueueObject(kind: Int32, object: ref<IScriptable>, a: Float, b: Float)
  public static native func TakeObjects(kind: Int32) -> array<TandemQueuedObject>
  // Game thread: we call `entity`'s wrapped callback ourselves until
  // SetPassing(no entity); its wrap asks IsPassing and lets that call through.
  public static native func SetPassing(entity: EntityID)
  public static native func IsPassing(entity: EntityID) -> Bool
}

// The queues (kKinds in the .cpp).
public abstract class TandemStreamKind {
  public static func Device() -> Int32 { return 0; }
  public static func DeviceTouched() -> Int32 { return 1; }
  public static func Vehicle() -> Int32 { return 2; }
  public static func Loot() -> Int32 { return 3; }
  // Item entities appearing while the host's scene plays (Scenes.reds, props).
  public static func Prop() -> Int32 { return 4; }
  // A breach's outcome on a device, on an NPC (attached: won).
  public static func BreachDevice() -> Int32 { return 5; }
  public static func BreachNpc() -> Int32 { return 6; }
  // The Ping quickhack reached a device: its network pulses from it.
  public static func NetworkPing() -> Int32 { return 7; }
  // Our V got into a vehicle (entity: the vehicle, cls: the seat).
  public static func Mounted() -> Int32 { return 8; }
  // An NPC came into our world (attached; Attitudes.reds: V's attitudes on
  // the puppets), or the game changed something its animation reads (not
  // attached, cls: n"high", n"upper", n"stance", n"weapon", n"workspot";
  // NpcAnims.reds). One taker, which splits them: TandemAttitudes.Drain.
  public static func Npc() -> Int32 { return 9; }
  // Our V used a security locker (entity: the locker; attached: it hands
  // its weapons in, else takes them back; VRecord.reds).
  public static func SecurityLocker() -> Int32 { return 10; }
  // Our V picked on the radio wheel or popup (QuickSlotsManager
  // .SendRadioEvent; Radio.reds: a passenger's own pick is kept).
  public static func RadioPick() -> Int32 { return 11; }
  // A container or a loose item of the world came in (SharedLoot.reds).
  public static func LootPlace() -> Int32 { return 12; }
}

// The point queues (kPointKinds in the .cpp).
public abstract class TandemPointKind {
  // A piece of the world broke (entity and name: the placed entity and its
  // destruction component, when it is one).
  public static func Fracture() -> Int32 { return 0; }
  // A device fired its weapon (other: what at), turned to a target or let
  // go of it (value: 0 idle, 1 aim).
  public static func DeviceShot() -> Int32 { return 1; }
  public static func DeviceAim() -> Int32 { return 2; }
  // A grenade bounced (entity: the grenade; the place of the bounce; value:
  // the engine time of it, in milliseconds).
  public static func ThrowBounce() -> Int32 { return 3; }
  // A placed entity's physics body touched something (Props.reds; other:
  // what it touched; name: its component; the place of the touch; value:
  // the impulse in hundredths).
  public static func PropTouch() -> Int32 { return 4; }
  // Our V's takeover of a car was refused (entity: the car; value: the
  // player who drives it, remotely or at its wheel; RemoteView.reds).
  public static func RemoteRefused() -> Int32 { return 5; }
  // The damage pipeline's job (DamageSystem, Combat.reds; research
  // engine/combat.md §13.227) to the tick. A hit our game ran on a player's
  // puppet (entity: its attacker; x: when, HitsTaken's clock; value: the
  // player; HitsTaken.reds).
  public static func NativeHit() -> Int32 { return 6; }
  // A hit on a fist fight's opponent dropped (value: the npc; x: the
  // player whose hit it was; Contests.reds).
  public static func ContestDropped() -> Int32 { return 7; }
  // An NPC's behaviour (job threads): a vehicle's driver chases a target,
  // or none (entity: the driver; other: the target; Wheels.reds Chases).
  public static func Chase() -> Int32 { return 8; }
  // A remote V's puppet crossed a security area's edge (entity: the area;
  // other: the puppet; value: 1 in, 0 out; Trespass.reds).
  public static func Trespass() -> Int32 { return 9; }
  // A guard saw it cross in (entity: the guard; other: the puppet; the
  // puppet's place; Trespass.reds).
  public static func TrespassSeen() -> Int32 { return 10; }
  // An NPC's unknown threat of a puppet, taken off to be injected again
  // as a new, hostile one once its tracker has dropped it (entity: the NPC;
  // other: the puppet; value: the ticks waited; x, y: the accuracy and
  // cooldown asked; z: its persistence mask; Threats.reds Renew).
  public static func ThreatRenewed() -> Int32 { return 11; }
  // A persistence asked of a puppet's threat that may be one taken off
  // there (entity: the NPC; other: the puppet; value: the source; x: 1 on,
  // 0 off; Threats.reds AskedPersistence).
  public static func ThreatPersistence() -> Int32 { return 12; }
  // A neutral NPC, or a zone's whole group, turned on a V by what that V did
  // (other: the V; name: the attitude group turned; value: 1 the group
  // table itself changed, which the save keeps; Anger.reds).
  public static func Anger() -> Int32 { return 13; }
  // An officer we run turned on a remote V for what it saw that V do
  // (entity: the officer; other: the puppet, and its place; Police.reds).
  public static func PoliceCause() -> Int32 { return 14; }
  // A quickhack's upload began (entity: its target; other: who hacks;
  // Hacks.reds).
  public static func UploadBegan() -> Int32 { return 15; }
}

// The object queues (kObjectKinds in the .cpp).
public abstract class TandemObjectKind {
  // A proxy's bullet sped up to catch up with the host's timeline
  // (object: the bullet; a: when it ends; b: its own speed after;
  // Shots.reds SetUp, from its OnProjectileInitialize).
  public static func CatchUp() -> Int32 { return 0; }
  // What our projectiles' hooks and our V's weapon state machine saw: a
  // throw, its end, a smart round (object: a TandemThrowNews; Throws.reds).
  public static func Throw() -> Int32 { return 1; }
  // Our V's side of a takedown, a grapple or a carried body, seen by its
  // state machines and the devices' events (object: a TandemTakedownNews;
  // Takedowns.reds).
  public static func Takedown() -> Int32 { return 2; }
  // A vehicle's dents or a part off, as its component heard them (object:
  // a TandemDentNews; Wheels.reds TakeDents).
  public static func Dent() -> Int32 { return 3; }
  // An important item come into our V's inventory (object: its item data;
  // a: its quantity; b: 1 a quest's prop; Loot.reds Added, from
  // PlayerPuppet.OnItemAddedToInventory).
  public static func ItemAdded() -> Int32 { return 4; }
  // An NPC fell, dead or knocked out (object: a TandemFellNews: what it held;
  // SharedLoot.reds).
  public static func Fell() -> Int32 { return 5; }
}
