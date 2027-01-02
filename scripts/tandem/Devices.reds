// Devices and world objects in co-op (docs/architecture/devices.md;
// engine facts: docs/research/engine/devices.md).
//
// A door one player opens is open for everyone, a camera one player turns
// is turned for everyone, a barrel that blew up is gone in every game. The
// host's game owns each device: the session keeps a record of what every
// device anyone touched or asked about is (core tandem/devices.hpp), and
// every game brings its own copy of the device to it, the game's own way
// (the actions quests use, so it opens with its animation and sound).
//
// - A device is named by its entity's id (placed in the world: the same in
//   every game) and the class of its persistent state. Its state lives in
//   that persistent state, which exists whether the device is streamed in
//   or not: all of this works on devices nobody stands next to.
// - What a device is: its status (on, off, unpowered, disabled), a set of
//   bits (Bit* below) and one number (a lift's floor, a radio's station, a
//   security system's state).
// - Host: we look at the devices around our V a few dozen a frame, and at
//   those whose state just handled an action; what changed is reported and
//   the session tells everyone. A guest's question about a device (it came
//   into its world) is answered from ours.
// - Guest: our V operates a device and it changes here at once (no wait on
//   the network); we see the change the same way and tell the host, which
//   brings its own copy to that state and answers for everyone. When
//   someone else was first, or the host's game refuses, the host's word
//   comes back and our copy follows it. What the host says of any device is
//   applied here, and what our own save had is remembered for every device
//   the session changed (our own V's doing too): when the session ends, our
//   world is put back as it was (as the journal is, Story.reds).
// - Devices that sense and shoot (cameras, turrets, mines, lasers) run in
//   every game against that game's own V: a turret's hits on a V are its
//   own game's (the host forwards none of a device's, Combat.reds), its
//   state (on, off, friendly, destroyed) and the alarm are the host's.
// - An explosion is played in every game (ForceDetonate): it hurts each
//   game's own V there, and NPCs in the host's game only (a guest's blast
//   takes nothing from its proxies, and no game forwards a device's hit on
//   a puppet: Combat.reds).
//
// tools/game.sh cmd device | device near [KIND] | device goto [KIND [M]] |
// device find KIND [M [D]] (the game's entity list, M m round our V: 1000;
// D: our V goes D m from the nearest) |
// device tell [KIND] (the session hears what it is, as if our V just made
// it so: tandem-peer --device-answer then knows it) |
// device open|close|lock|unlock|on|off|break|mend|explode|distract|friendly|
// hostile [KIND] | device floor N|other | device station N |
// device hack distract|glitch|overload|activate|blast|noise [KIND|ENTITY [S]] |
// device crowd N KIND|ENTITY [M [RECORD [TURN]]]
// KIND: door autodoor (opens itself) lift camera turret sentry (not the
// police's) barrel (whole) mine (a placed trap, whole) ap radio vending
// billboard tv speaker jukebox arcade light fusebox generator activated
// locker (a club's security locker) any, or a device's entity (hex, as near names it: the partner goes to our
// door, locked or not in its world). near and
// goto look 200 m around our V (goto puts it beside the device, or M m from
// it on our side), the rest 40 m.

public class TandemDevice {
  public let entity: EntityID;
  public let cls: CName;
  // Its entity is in our world; when it came (we look a moment later).
  public let attached: Bool;
  public let since: Float;
  // What its persistent state was at our last look.
  public let seen: Bool;
  public let status: Int32;
  public let flags: Int32;
  public let value: Int32;
  // The session's word on it (guest), or what a guest made a device our
  // game has no state for yet (host): applied when it differs.
  public let known: Bool;
  public let wantStatus: Int32;
  public let wantFlags: Int32;
  public let wantValue: Int32;
  // Guest: what our own save had (at our first look), and whether the
  // session changed the device since: put back when it ends.
  public let kept: Bool;
  public let ownStatus: Int32;
  public let ownFlags: Int32;
  public let ownValue: Int32;
  // ...and a camera's or turret's own attitude, as its save had it (bits:
  // 1 changed, 2 by a quest, 4 to a group friendly to the player's; its
  // entity's group when it was in our world): FlagsOf folds them into one
  // bit, and a quest's hostile force a host's word turned and turned back
  // was lost from our save (pass 6).
  public let ownAttitudeRead: Bool;
  public let ownAttitude: Int32;
  public let ownGroup: CName;
  // We are changing it ourselves until then: what it does meanwhile is not
  // our V's doing (guest), and is not reported half-way (host).
  public let settleUntil: Float;
  // Host: the player whose request we applied; the answer is due then.
  public let by: Uint32;
  public let answerAt: Float;
  // Guest: it would not become what the host says: tried again, a few times.
  public let tries: Int32;
  public let nextTry: Float;
  // Its state handled an action: look now.
  public let dirty: Bool;
  // Guest: named by the host before a resync and not again since.
  public let stale: Bool;
  // Guest: our V's change of it waits for the host's verdict on a quest
  // interaction (Interact.reds) until then: not said meanwhile.
  public let heldUntil: Float;
  public let heldChanged: Bool;
  // The player whose doing its state is (0: nobody's we know): a partner's
  // hack of an enemy's device is marked while it lasts (UpdateMarks).
  public let hackedBy: Uint32;
  public let mark: NewMappinID;
  public let markBy: Uint32;
  // A camera or turret we made friendly to every V here (KeepFriendly):
  // undone when the session's word clears it.
  public let befriended: Bool;
  // The quickhack our copy plays (ours, or another player's replayed:
  // PlayHack), whose, and when it ends (engine time; 0: none).
  public let hackBy: Uint32;
  public let hackUntil: Float;
  // The kind of the other player's hack it played last (-1: none).
  public let hackKind: Int32;
  // Another player's hack our copy plays is marked until then.
  public let markUntil: Float;
}

// A hack's action waiting for the device's willing investigators (core
// devices::PrimeSeconds; TandemDevices.RunHack): run at `at`, its end at
// `until` (engine time), `said` once run.
public class TandemPrimedHack {
  public let entity: EntityID;
  public let name: String;
  public let ps: ref<ScriptableDeviceComponentPS>;
  public let action: ref<ScriptableDeviceAction>;
  public let at: Float;
  public let until: Float;
  public let said: String;
  // Once run: our game's NPCs it listed, looked at again at `at`
  // (LookersReport), first while the squad's ticket is decided, then once
  // they went or stood; when the action ran.
  public let listed: array<EntityID>;
  public let looks: Int32;
  public let ran: Float;
  // Between the two looks, each listed NPC's walk as last logged
  // (WatchWalks), by its index in `listed`.
  public let walks: array<String>;
}

public class TandemDevices extends ScriptableSystem {
  private let m_devices: array<ref<TandemDevice>>;
  // The same devices by their entity's (32-bit) hash: a drive through the
  // city attaches hundreds a minute, each found without walking the list.
  private let m_index: ref<inkHashMap>;
  // Sensor devices of ours no id names in every game (spawned: a camera, a
  // turret, a sniper nest): found by their place when another player holds
  // one (Turrets.reds, TurretHands by place; remote-views.md).
  private let m_spawnedSensors: array<EntityID>;
  private let m_collisions: Int32;
  private let m_cursor: Int32;
  // The looks due since the last frame (LookAround), and when that was.
  private let m_looksDue: Float;
  private let m_lookedAt: Float;
  // In a session, as whom (0: none), and as its host.
  private let m_you: Uint32;
  private let m_host: Bool;
  private let m_dirty: Bool;
  // Guest: when the host began to send its record again (0: not).
  private let m_resetAt: Float;
  private let m_logged: Int32;
  private let m_loggedSince: Float;
  // When the partners' hacks were last marked (UpdateMarks).
  private let m_marksAt: Float;
  // Hacks waiting for their investigators (RunHack), and the last tick's time.
  private let m_primed: array<ref<TandemPrimedHack>>;
  // The same once run, until their investigators are looked at again.
  private let m_looking: array<ref<TandemPrimedHack>>;
  private let m_now: Float;
  // The lifts of our world and who rides them (Lifts.reds).
  private let m_lifts: ref<TandemLifts>;

  public func Lifts() -> ref<TandemLifts> {
    if !IsDefined(this.m_lifts) {
      this.m_lifts = TandemLifts.New(this.GetGameInstance());
    }
    return this.m_lifts;
  }
  // The recorder, solo (recorder_full: RecordTick): our game looks as a
  // host's, player 1, and only reports.
  private let m_recording: Bool;

  public static func Get(game: GameInstance) -> ref<TandemDevices> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemDevices") as TandemDevices;
  }

  // Guest: the host's story holds a door locked within `radius` of our V that
  // our own save leaves open (shut behind the host's V once through: the way
  // out of All Foods, 2027-01-01): it may have left ours inside.
  public func ShutIn(radius: Float) -> Bool {
    let doors = this.ShutDoors(radius);
    return ArraySize(doors) > 0;
  }

  // One of them between a player at `host` and our V (Company.reds).
  public static func AnyBetween(doors: array<Vector4>, host: Vector4, ours: Vector4) -> Bool {
    for door in doors {
      if TandemStory.DoorBetween(host, ours, door) {
        return true;
      }
    }
    return false;
  }

  // Where those doors stand (locked, or sealed).
  public func ShutDoors(radius: Float) -> array<Vector4> {
    let doors: array<Vector4>;
    let local = GetPlayer(this.GetGameInstance());
    if this.m_host || !IsDefined(local) {
      return doors;
    }
    let places = [local.GetWorldPosition()];
    for device in this.m_devices {
      if device.attached && device.known && device.seen && TandemDevices.Shut(device.wantFlags) && !TandemDevices.Shut(device.ownFlags) {
        let body = GameInstance.FindEntityByID(this.GetGameInstance(), device.entity) as Door;
        if IsDefined(body) && TandemDevices.Within(body.GetWorldPosition(), places, radius) {
          ArrayPush(doors, body.GetWorldPosition());
        }
      }
    }
    return doors;
  }

  private static func Shut(flags: Int32) -> Bool {
    return TandemDevices.Has(flags, TandemDevices.BitLocked()) || TandemDevices.Has(flags, TandemDevices.BitSealed());
  }

  // The attitude groups of the cameras and turrets in our world within
  // `radius` of these places, and of their security systems: V's relations
  // to them must reach the puppets though no NPC of theirs is near
  // (Attitudes.reds, See).
  public func SensorGroupsNear(places: array<Vector4>, radius: Float) -> array<CName> {
    let groups: array<CName>;
    for device in this.m_devices {
      let body = device.attached ? GameInstance.FindEntityByID(this.GetGameInstance(), device.entity) as SensorDevice : null;
      if IsDefined(body) && TandemDevices.Within(body.GetWorldPosition(), places, radius) {
        let agent = body.GetAttitudeAgent();
        TandemDevices.AddGroup(groups, IsDefined(agent) ? agent.GetAttitudeGroup() : n"None");
        let ps = body.GetDevicePS();
        let security = IsDefined(ps) ? ps.GetSecuritySystem() : null;
        TandemDevices.AddGroup(groups, IsDefined(security) ? security.GetSecuritySystemAttitudeGroupName() : n"None");
      }
    }
    return groups;
  }

  private static func AddGroup(out groups: array<CName>, group: CName) -> Void {
    if IsNameValid(group) && !ArrayContains(groups, group) {
      ArrayPush(groups, group);
    }
  }

  private static func Within(at: Vector4, places: array<Vector4>, radius: Float) -> Bool {
    for place in places {
      if Vector4.Distance(at, place) <= radius {
        return true;
      }
    }
    return false;
  }

  // ---- what a device is ----

  public static func BitOpen() -> Int32 { return 1; }
  public static func BitLocked() -> Int32 { return 2; }
  public static func BitSealed() -> Int32 { return 4; }
  public static func BitBroken() -> Int32 { return 8; }
  public static func BitExploded() -> Int32 { return 16; }
  public static func BitHacked() -> Int32 { return 32; }
  public static func BitFriendly() -> Int32 { return 64; }
  public static func BitExposed() -> Int32 { return 128; }
  public static func BitBreached() -> Int32 { return 256; }
  // 512 (a lift on its way) is not sent: its value says where it goes.
  public static func BitGlitching() -> Int32 { return 1024; }
  // A lift a quest holds on its way (QuestStopElevator).
  public static func BitPaused() -> Int32 { return 2048; }
  // Its durability type (neither: DESTRUCTIBLE), a quest's
  // QuestForceIndestructible or QuestForceInvulnerable included.
  public static func BitIndestructible() -> Int32 { return 4096; }
  public static func BitInvulnerable() -> Int32 { return 8192; }

  private static func Has(flags: Int32, bit: Int32) -> Bool {
    return (flags & bit) != 0;
  }

  private static func Differ(a: Int32, b: Int32, bit: Int32) -> Bool {
    return (a & bit) != (b & bit);
  }

  private static func With(flags: Int32, bit: Int32) -> Int32 {
    return TandemDevices.Has(flags, bit) ? flags : flags + bit;
  }

  private static func Without(flags: Int32, bit: Int32) -> Int32 {
    return TandemDevices.Has(flags, bit) ? flags - bit : flags;
  }

  // A device we follow: placed in the world (the same id in every game),
  // its state the device kind's (a vehicle's is the car sync's).
  private static func Follows(ps: ref<ScriptableDeviceComponentPS>) -> Bool {
    if !IsDefined(ps) || IsDefined(ps as VehicleComponentPS) {
      return false;
    }
    let id = ps.GetID();
    if !PersistentID.IsDefined(id) || PersistentID.IsDynamic(id) {
      return false;
    }
    return Equals(PersistentID.GetComponentName(id), n"controller");
  }

  private func StateOf(device: ref<TandemDevice>) -> ref<ScriptableDeviceComponentPS> {
    let id = CreatePersistentID(device.entity, n"controller");
    return GameInstance.GetPersistencySystem(this.GetGameInstance()).GetConstAccessToPSObject(id, device.cls) as ScriptableDeviceComponentPS;
  }

  private static func StatusOf(ps: ref<ScriptableDeviceComponentPS>) -> Int32 {
    let status = EnumInt(ps.GetDeviceState());
    if status < -2 {
      return -2;
    }
    // INVALID (2): a device that is nothing in particular counts as on.
    return status > 1 ? 1 : status;
  }

  // A camera or turret turned (devices::Turned): held by a player, or its
  // attitude changed by a player (Friendly Mode, a breach's daemon: the
  // game's SetDeviceAttitude), or by a quest's QuestForceAttitude to a group
  // friendly to the player's. A quest's "hostile" or "neutral" (q112, q115,
  // q301, mq015: research devices.md) sets the same IsAttitudeChanged: read
  // as friendly, its turrets took no V for a target in every game.
  public static func Turned(sensor: ref<SensorDeviceControllerPS>) -> Bool {
    if !IsDefined(sensor) {
      return false;
    }
    return TandemDeviceNative.Turned(sensor.IsControlledByPlayer(), sensor.IsAttitudeChanged(), sensor.tandemQuestAttitude, sensor.tandemQuestFriendly);
  }

  // Whose change of the attitude it was (the wraps at the end of this
  // file): a quest's force, to a group friendly to the player's or not; or
  // a player's turn, whatever a quest forced before.
  public static func QuestForced(sensor: ref<SensorDeviceControllerPS>, friendly: Bool) -> Void {
    sensor.tandemQuestAttitude = true;
    sensor.tandemQuestFriendly = friendly;
  }

  public static func PlayerTurned(sensor: ref<SensorDeviceControllerPS>) -> Void {
    sensor.tandemQuestAttitude = false;
  }

  // A quest's attitude group, as the player sees it: the player's own, or
  // one friendly to it.
  public static func FriendlyToPlayer(game: GameInstance, group: CName) -> Bool {
    let player = GetPlayer(game);
    let agent = IsDefined(player) ? player.GetAttitudeAgent() : null;
    if !IsDefined(agent) || !IsNameValid(group) {
      return false;
    }
    let ours = agent.GetAttitudeGroup();
    return Equals(group, ours) || Equals(GameInstance.GetAttitudeSystem(game).GetAttitudeRelation(group, ours), EAIAttitude.AIA_Friendly);
  }

  // A camera's or turret's attitude as its state keeps it (bits: 1
  // changed, 2 by a quest, 4 to a group friendly to the player's); -1: not
  // one.
  public static func AttitudeOf(ps: ref<ScriptableDeviceComponentPS>) -> Int32 {
    let sensor = ps as SensorDeviceControllerPS;
    if !IsDefined(sensor) {
      return -1;
    }
    let bits = 0;
    if sensor.IsAttitudeChanged() {
      bits += 1;
    }
    if sensor.tandemQuestAttitude {
      bits += 2;
    }
    if sensor.tandemQuestFriendly {
      bits += 4;
    }
    return bits;
  }

  private static func FlagsOf(ps: ref<ScriptableDeviceComponentPS>) -> Int32 {
    let flags = 0;
    if EnumInt(ps.GetDurabilityState()) >= 2 {
      flags += TandemDevices.BitBroken();
    }
    // A quest's setting a guest's frozen story never ran is the host's word
    // like the rest: its copy takes no damage either (devices.md, Open).
    let durability = ps.GetDurabilityType();
    if Equals(durability, EDeviceDurabilityType.INDESTRUCTIBLE) {
      flags += TandemDevices.BitIndestructible();
    } else if Equals(durability, EDeviceDurabilityType.INVULNERABLE) {
      flags += TandemDevices.BitInvulnerable();
    }
    if ps.WasQuickHacked() {
      flags += TandemDevices.BitHacked();
    }
    // The device's own exposure (a breach), not the world's default: with
    // the ping preset's QuickHacksExposedByDefault every device reads
    // exposed and no revoke clears it (final.reds (2.50):28234, :132306),
    // so a host's word without the bit never matched (devices-barrel-record:
    // "will not become what the host has", 2026-11-28).
    if ps.IsQuickHacksExposed() && !NetworkSystem.QuickHacksExposedByDefault(ps.GetGameInstance()) {
      flags += TandemDevices.BitExposed();
    }
    if ps.IsGlitching() {
      flags += TandemDevices.BitGlitching();
    }
    let door = ps as DoorControllerPS;
    if IsDefined(door) {
      if door.IsOpen() {
        flags += TandemDevices.BitOpen();
      }
      if door.IsLocked() {
        flags += TandemDevices.BitLocked();
      }
      if door.IsSealed() {
        flags += TandemDevices.BitSealed();
      }
    }
    let explosive = ps as ExplosiveDeviceControllerPS;
    if IsDefined(explosive) && explosive.IsExploded() {
      flags += TandemDevices.BitExploded();
    }
    // A camera or turret turned (Friendly Mode, a breach's daemon, a quest),
    // or in a player's hands (the takeover): friendly to every V in every
    // other game while it lasts.
    let sensor = ps as SensorDeviceControllerPS;
    if IsDefined(sensor) && TandemDevices.Turned(sensor) {
      flags += TandemDevices.BitFriendly();
    }
    let point = ps as AccessPointControllerPS;
    if IsDefined(point) && point.IsNetworkBreached() {
      flags += TandemDevices.BitBreached();
    }
    let lift = ps as LiftControllerPS;
    if IsDefined(lift) && Equals(lift.GetMovementState(), gamePlatformMovementState.Paused) {
      flags += TandemDevices.BitPaused();
    }
    return flags;
  }

  private static func ValueOf(ps: ref<ScriptableDeviceComponentPS>) -> Int32 {
    let lift = ps as LiftControllerPS;
    if IsDefined(lift) {
      // On its way: where it goes, so every game's lift leaves together
      // (core devices::LiftFloor; one a quest paused: SeenValueOf).
      return TandemDeviceNative.LiftFloor(EnumInt(lift.GetMovementState()), lift.GetTargetFloor(), lift.GetActiveFloor(), -1);
    }
    let media = ps as MediaDeviceControllerPS;
    if IsDefined(media) {
      return media.GetActiveStationIndex();
    }
    let security = ps as SecuritySystemControllerPS;
    if IsDefined(security) {
      return EnumInt(security.GetSecurityState());
    }
    // A disposal container: the bodies it still takes (its door, light and
    // frost follow: DisposalDevice.UpdateLightAppearance).
    let disposal = ps as DisposalDeviceControllerPS;
    if IsDefined(disposal) {
      return Max(disposal.GetNumberOfUses(), 0);
    }
    return -1;
  }

  // A device's value as our look takes it: a lift a quest paused keeps
  // the floor our last look read (its target, mid-ride), not the one it
  // left (core devices::LiftFloor).
  private func SeenValueOf(device: ref<TandemDevice>, ps: ref<ScriptableDeviceComponentPS>) -> Int32 {
    let lift = ps as LiftControllerPS;
    if IsDefined(lift) {
      return TandemDeviceNative.LiftFloor(EnumInt(lift.GetMovementState()), lift.GetTargetFloor(), lift.GetActiveFloor(), device.seen ? device.value : -1);
    }
    return TandemDevices.ValueOf(ps);
  }

  // ---- the devices we follow ----

  private static func KeyOf(entity: EntityID) -> Uint64 {
    return Cast<Uint64>(EntityID.GetHash(entity));
  }

  private func Find(entity: EntityID, cls: CName) -> ref<TandemDevice> {
    if !IsDefined(this.m_index) {
      return null;
    }
    let first = this.m_index.Get(TandemDevices.KeyOf(entity)) as TandemDevice;
    if !IsDefined(first) {
      return null;
    }
    if first.entity == entity && Equals(first.cls, cls) {
      return first;
    }
    // Two entities with one short hash (or two states of one entity): the
    // second is only in the list.
    for device in this.m_devices {
      if device.entity == entity && Equals(device.cls, cls) {
        return device;
      }
    }
    return null;
  }

  private func Track(entity: EntityID, cls: CName) -> ref<TandemDevice> {
    let device = this.Find(entity, cls);
    if !IsDefined(device) {
      device = new TandemDevice();
      device.entity = entity;
      device.cls = cls;
      device.hackKind = -1;
      ArrayPush(this.m_devices, device);
      if !IsDefined(this.m_index) {
        this.m_index = new inkHashMap();
      }
      let key = TandemDevices.KeyOf(entity);
      if !this.m_index.KeyExist(key) {
        this.m_index.Insert(key, device);
      } else {
        this.m_collisions += 1;
      }
    }
    return device;
  }

  // Out of the list (the caller erases it there) and out of the index.
  private func Unindex(device: ref<TandemDevice>) -> Void {
    if !IsDefined(this.m_index) {
      return;
    }
    let key = TandemDevices.KeyOf(device.entity);
    if this.m_index.Get(key) == device {
      this.m_index.Remove(key);
      if this.m_collisions == 0 {
        return;
      }
      // Another one behind the same key takes its place.
      for other in this.m_devices {
        if other != device && TandemDevices.KeyOf(other.entity) == key {
          this.m_index.Insert(key, other);
          return;
        }
      }
    }
  }

  private func Now() -> Float {
    return EngineTime.ToFloat(GameInstance.GetEngineTime(this.GetGameInstance()));
  }

  // Every tick, session or not (TandemSystem.OnTick): the devices that
  // came, went or were touched since, as their wraps queued them (below).
  public func Drain() -> Void {
    let game = this.GetGameInstance();
    let streamed = TandemStreaming.TakeStreamed(TandemStreamKind.Device());
    for event in streamed {
      if event.attached {
        // Gone again since: its detach is further down the queue.
        this.Attached(GameInstance.FindEntityByID(game, event.entity) as Device);
      } else {
        this.Detached(event.entity);
      }
    }
    let touched = TandemStreaming.TakeStreamed(TandemStreamKind.DeviceTouched());
    for event in touched {
      this.Touched(event.entity, event.cls);
    }
    // Out of a session, the hacks queued are nobody's to hear.
    if this.m_you == 0u || this.m_recording {
      let ours = TandemDeviceNative.TakeOurHacks();
      let theirs = TandemDeviceNative.TakeHacks();
      if ArraySize(ours) + ArraySize(theirs) > 0 {
        TandemNative.LogDebug(s"devices: \(ArraySize(ours) + ArraySize(theirs)) hack(s) out of a session, dropped");
      }
    }
  }

  // A device came into our world (Device.OnGameAttached), session or not.
  private func Attached(owner: ref<Device>) -> Void {
    if !IsDefined(owner) {
      return;
    }
    let ps = owner.GetDevicePS();
    if !TandemDevices.Follows(ps) {
      if IsDefined(owner as SensorDevice) && !EntityID.IsStatic(owner.GetEntityID()) && !ArrayContains(this.m_spawnedSensors, owner.GetEntityID()) {
        ArrayPush(this.m_spawnedSensors, owner.GetEntityID());
      }
      return;
    }
    let device = this.Track(owner.GetEntityID(), ps.GetClassName());
    // Streamed in again (a device the session keeps while it is away): its
    // state is our world's own again, read anew by its first look, not a
    // change of ours. Seen from before, a guest's doors that came back
    // locked, then unlocked, were each asked of the host as its V's doing,
    // and the host's doors followed (pair-devices-door, 2026-11-28).
    if !device.attached {
      device.seen = false;
    }
    device.attached = true;
    device.since = this.Now();
    this.Lifts().Came(owner);
  }

  // ...and went (Device.OnDetach): every state we follow of that entity (its
  // own may be gone by now). Forgotten unless the session says something of
  // it, or it is ours to put back.
  private func Detached(entity: EntityID) -> Void {
    ArrayRemove(this.m_spawnedSensors, entity);
    this.Lifts().Went(entity);
    if !IsDefined(this.m_index) {
      return;
    }
    let first = this.m_index.Get(TandemDevices.KeyOf(entity)) as TandemDevice;
    if !IsDefined(first) {
      return;
    }
    if this.m_collisions == 0 {
      if first.entity == entity {
        first.attached = false;
        this.Unmark(first);
        if this.Idle(first) {
          this.Drop(first);
        }
      }
      return;
    }
    // Two entities with one short hash (or two states of one entity): the
    // others are only in the list.
    let gone: array<ref<TandemDevice>>;
    for device in this.m_devices {
      if device.entity == entity {
        ArrayPush(gone, device);
      }
    }
    for device in gone {
      device.attached = false;
      this.Unmark(device);
      if this.Idle(device) {
        this.Drop(device);
      }
    }
  }

  // A device's state handled an action (ScriptableDeviceComponentPS.Notify),
  // from any thread: queued with its entity and class if we follow it.
  public static func QueueTouched(ps: ref<ScriptableDeviceComponentPS>) -> Void {
    if TandemDevices.Follows(ps) {
      TandemStreaming.QueueStreamed(TandemStreamKind.DeviceTouched(), PersistentID.ExtractEntityID(ps.GetID()), ps.GetClassName(), true);
    }
  }

  // ...taken on the next tick: looked at then.
  private func Touched(entity: EntityID, cls: CName) -> Void {
    if this.m_you == 0u {
      return;
    }
    let device = this.Track(entity, cls);
    device.dirty = true;
    this.m_dirty = true;
  }

  // A lift left, stands or is at another floor (Lifts.reds).
  public func LookSoon(entity: EntityID, cls: CName) -> Void {
    this.Touched(entity, cls);
  }

  // ---- quest interactions (Interact.reds) ----

  // Guest: our V is about to operate this device and the host's game is
  // asked whether the use is its own: what our copy becomes meanwhile is not
  // said (the host's own doing of it will answer for everyone).
  public func Hold(entity: EntityID, cls: CName, seconds: Float) -> Void {
    if this.m_you == 0u || this.m_host {
      return;
    }
    let device = this.Track(entity, cls);
    device.heldUntil = this.Now() + seconds;
    device.heldChanged = false;
  }

  // Guest: the verdict came. report: the use was ours after all (nothing of
  // the host's quest, someone else's came first, the host's game has no
  // such thing): what our copy became is asked of the host the usual way.
  // Else (the host's V did it, or it was not ours to do): the host is asked
  // what the device is, and our copy follows its word when they differ.
  public func Release(entity: EntityID, cls: CName, report: Bool) -> Void {
    let device = this.Find(entity, cls);
    if !IsDefined(device) {
      return;
    }
    device.heldUntil = 0.0;
    let changed = device.heldChanged;
    device.heldChanged = false;
    let ps = this.StateOf(device);
    if !changed || this.m_you == 0u || !IsDefined(ps) {
      return;
    }
    if report {
      let status = TandemDevices.StatusOf(ps);
      let flags = TandemDevices.FlagsOf(ps);
      let value = TandemDevices.ValueOf(ps);
      TandemNative.UseDevice(device.entity, device.cls, status, flags, value);
      // The same words as any change of ours, and why it waited.
      this.LogSome(s"devices: \(TandemDevices.Name(device)) changed here (\(TandemDevices.Describe(status, flags, value))): asked of the host (a quest interaction that was ours)");
    } else {
      TandemNative.AskDevice(device.entity, device.cls, TandemDevices.StatusOf(ps), TandemDevices.FlagsOf(ps), TandemDevices.ValueOf(ps));
    }
  }

  // Host: our V is doing guest `player`'s use of this device: what it
  // becomes is said in that guest's name, a moment later.
  public func PerformedFor(entity: EntityID, cls: CName, player: Uint32) -> Void {
    if this.m_you == 0u || !this.m_host {
      return;
    }
    let device = this.Track(entity, cls);
    let ps = this.StateOf(device);
    if IsDefined(ps) && !device.seen {
      device.seen = true;
      device.status = TandemDevices.StatusOf(ps);
      device.flags = TandemDevices.FlagsOf(ps);
      device.value = TandemDevices.ValueOf(ps);
    }
    device.by = player;
    device.answerAt = this.Now() + 0.25;
    device.settleUntil = device.answerAt;
  }

  // Not in our world and nothing of the session's: no need to remember it.
  private func Idle(device: ref<TandemDevice>) -> Bool {
    return !device.attached && !device.known && !device.kept && !device.stale && device.answerAt == 0.0 && !device.befriended;
  }

  // ---- the session ----

  public func Begin() -> Void {
    this.m_you = 0u;
    this.m_resetAt = 0.0;
    // Looked at afresh, as this session finds them.
    for device in this.m_devices {
      this.Forget(device);
    }
  }

  private func Forget(device: ref<TandemDevice>) -> Void {
    device.seen = false;
    device.known = false;
    device.kept = false;
    device.ownAttitudeRead = false;
    device.stale = false;
    device.dirty = false;
    device.by = 0u;
    device.answerAt = 0.0;
    device.settleUntil = 0.0;
    device.tries = 0;
    device.nextTry = 0.0;
    device.hackedBy = 0u;
    device.befriended = false;
    device.hackBy = 0u;
    device.hackUntil = 0.0;
    device.hackKind = -1;
    device.markUntil = 0.0;
    this.Unmark(device);
  }

  // The session is over. worldStays (we stay in this game) and we were a
  // guest: every device the host's word changed goes back to what our own
  // save had, quietly, loaded or not.
  public func End(worldStays: Bool) -> Void {
    let back = 0;
    if worldStays && this.m_you != 0u && !this.m_host {
      for device in this.m_devices {
        if device.kept && this.PutBack(device) {
          back += 1;
        }
      }
    }
    this.Lifts().End(worldStays);
    if this.m_you != 0u {
      TandemNative.Log(s"devices: session over, \(ArraySize(this.m_devices)) followed, \(back) put back as our own save had them");
    }
    this.m_you = 0u;
    this.m_host = false;
    this.m_resetAt = 0.0;
    let i = ArraySize(this.m_devices) - 1;
    while i >= 0 {
      let device = this.m_devices[i];
      this.Forget(device);
      if !device.attached {
        this.Unindex(device);
        ArrayErase(this.m_devices, i);
      }
      i -= 1;
    }
  }

  private func PutBack(device: ref<TandemDevice>) -> Bool {
    let ps = this.StateOf(device);
    if !IsDefined(ps) {
      return false;
    }
    let same = TandemDevices.StatusOf(ps) == device.ownStatus && TandemDevices.FlagsOf(ps) == device.ownFlags && TandemDevices.ValueOf(ps) == device.ownValue;
    let attitudeSame = !device.ownAttitudeRead || TandemDevices.AttitudeOf(ps) == device.ownAttitude;
    if same && attitudeSame {
      return false;
    }
    if !same {
      this.Apply(device, ps, device.ownStatus, device.ownFlags, device.ownValue, true, 0u);
    }
    if !attitudeSame {
      this.PutBackAttitude(device, ps);
    }
    return true;
  }

  // A camera's or turret's own attitude, read with its own state.
  private func KeepOwnAttitude(device: ref<TandemDevice>, ps: ref<ScriptableDeviceComponentPS>) -> Void {
    device.ownAttitude = TandemDevices.AttitudeOf(ps);
    device.ownAttitudeRead = device.ownAttitude >= 0;
    let body = GameInstance.FindEntityByID(this.GetGameInstance(), device.entity) as SensorDevice;
    let agent = IsDefined(body) ? body.GetAttitudeAgent() : null;
    device.ownGroup = IsDefined(agent) ? agent.GetAttitudeGroup() : n"None";
    // Forced idle with no turn of its own (no player's, no quest's): a
    // session's turn this game undid before TandemUntag existed, or an
    // earlier scenario's, kept by this game (persistent, never undone by
    // vanilla): it would lock nothing for good. The partner's copy of
    // camera 510a1d9b9ee7f3b5 read IDLEFORCED, not turned
    // (pair-devices-camera-watch, 2026-12-21).
    let sensor = ps as SensorDeviceControllerPS;
    if IsDefined(sensor) && device.ownAttitude == 0 && sensor.TandemUntag() {
      TandemNative.Log(s"devices: \(TandemNative.EntityHex(device.entity)) was forced idle, never turned: its idle lifted");
    }
  }

  // ...given back as its save had it: whose change it was, and its group.
  private func PutBackAttitude(device: ref<TandemDevice>, ps: ref<ScriptableDeviceComponentPS>) -> Void {
    let sensor = ps as SensorDeviceControllerPS;
    if !IsDefined(sensor) {
      return;
    }
    sensor.SetIsAttitudeChanged((device.ownAttitude & 1) != 0);
    // Not turned by its player in the save: a turn of the session's forced
    // it idle (TandemUntag), not the save.
    if (device.ownAttitude & 1) == 0 {
      sensor.TandemUntag();
    }
    sensor.tandemQuestAttitude = (device.ownAttitude & 2) != 0;
    sensor.tandemQuestFriendly = (device.ownAttitude & 4) != 0;
    let body = GameInstance.FindEntityByID(this.GetGameInstance(), device.entity) as SensorDevice;
    let agent = IsDefined(body) ? body.GetAttitudeAgent() : null;
    if IsDefined(agent) && IsNameValid(device.ownGroup) {
      agent.SetAttitudeGroup(device.ownGroup);
    }
  }

  // Every frame of a session (TandemSystem.OnTick). you: our player id,
  // 0 while the world loads.
  public func Tick(now: Float, you: Uint32) -> Void {
    if you == 0u {
      ArrayClear(this.m_primed);
      ArrayClear(this.m_looking);
      return;
    }
    this.m_now = now;
    if this.m_you != you {
      this.m_you = you;
      this.m_host = TandemNative.IsHost();
      let role = this.m_host ? "host" : "guest";
      TandemNative.Log(s"devices: following \(ArraySize(this.m_devices)) around us (\(role))");
    }
    // The hacks first: a lure another player's game told with the word of
    // the glitch it makes (a guest's request, the host's state) is the
    // glitch our copy plays (Apply).
    this.Hacks(now);
    this.HandleEvents(now);
    this.RunPrimed(now);
    this.LookersReport(now);
    this.LookAround(now);
    this.Lifts().Tick(now, you, this.m_host);
    if now - this.m_marksAt >= 0.5 || now < this.m_marksAt {
      this.m_marksAt = now;
      this.UpdateMarks();
    }
    // Guest: the host's record came again; what it no longer names goes
    // back to what our own save had.
    if this.m_resetAt > 0.0 && now - this.m_resetAt > 3.0 {
      this.m_resetAt = 0.0;
      for device in this.m_devices {
        if device.stale {
          device.stale = false;
          if device.kept && this.PutBack(device) {
            TandemNative.Log(s"devices: \(TandemDevices.Name(device)) is no longer the session's: back as our own save had it");
          }
          device.kept = false;
        }
      }
    }
  }

  // How many devices this frame looks at: 960 a second, 32 a frame at most,
  // as many at 30 frames a second as at 60 or 120, where a frame has less
  // room for them.
  private func LooksDue(now: Float) -> Int32 {
    // steps: looks are counted, a coarse clock's come out even over a second
    let passed = now - this.m_lookedAt;
    this.m_lookedAt = now;
    // steps: as above
    this.m_looksDue = passed < 0.0 ? 32.0 : MinF(this.m_looksDue + passed * 960.0, 32.0);
    let looks = FloorF(this.m_looksDue);
    this.m_looksDue -= Cast<Float>(looks);
    return looks;
  }

  // What an action just touched, then a share of the ones around us.
  private func LookAround(now: Float) -> Void {
    if this.m_dirty {
      this.m_dirty = false;
      let d = ArraySize(this.m_devices) - 1;
      while d >= 0 {
        let touched = this.m_devices[d];
        if touched.dirty {
          touched.dirty = false;
          this.Look(touched, now, true);
          if this.Idle(touched) {
            this.Unindex(touched);
            ArrayErase(this.m_devices, d);
          }
        }
        d -= 1;
      }
    }
    let count = ArraySize(this.m_devices);
    let budget = Min(count, this.LooksDue(now));
    if this.m_cursor >= count {
      this.m_cursor = 0;
    }
    while budget > 0 {
      budget -= 1;
      this.m_cursor += 1;
      if this.m_cursor >= count {
        this.m_cursor = 0;
      }
      let device = this.m_devices[this.m_cursor];
      if device.attached || device.answerAt > 0.0 {
        this.Look(device, now, false);
      }
    }
  }

  // The recorder, solo (System.reds RecordFull, recorder_full): the devices
  // around our V looked at as a host's game does, each change its word
  // (player 1's, nobody hears it: the recorder writes it). Reads only: no
  // camera turned, no hack heard, nothing applied.
  public func RecordTick(now: Float) -> Void {
    if !this.m_recording {
      this.m_recording = true;
      this.m_you = 1u;
      this.m_host = true;
      TandemNative.Log(s"devices: recording \(ArraySize(this.m_devices)) around us (solo)");
    }
    this.m_now = now;
    this.LookAround(now);
  }

  // The recorder stopped, or a session begins: the devices are read anew,
  // as they come into the world, by whatever looks next.
  public func RecordEnd() -> Void {
    if !this.m_recording {
      return;
    }
    this.m_recording = false;
    this.m_you = 0u;
    this.m_host = false;
    this.m_dirty = false;
    for device in this.m_devices {
      device.seen = false;
      device.dirty = false;
    }
  }

  private static func Name(device: ref<TandemDevice>) -> String {
    return s"\(TandemNative.EntityHex(device.entity)) \(NameToString(device.cls))";
  }

  // "on, open+hacked, value -1": what the logs (and the scenarios) read.
  private static func Describe(status: Int32, flags: Int32, value: Int32) -> String {
    let power = "on";
    if status == 0 {
      power = "off";
    } else if status == -1 {
      power = "unpowered";
    } else if status == -2 {
      power = "disabled";
    }
    let bits = "";
    bits = TandemDevices.Word(bits, flags, TandemDevices.BitOpen(), "open");
    bits = TandemDevices.Word(bits, flags, TandemDevices.BitLocked(), "locked");
    bits = TandemDevices.Word(bits, flags, TandemDevices.BitSealed(), "sealed");
    bits = TandemDevices.Word(bits, flags, TandemDevices.BitBroken(), "broken");
    bits = TandemDevices.Word(bits, flags, TandemDevices.BitExploded(), "exploded");
    bits = TandemDevices.Word(bits, flags, TandemDevices.BitHacked(), "hacked");
    bits = TandemDevices.Word(bits, flags, TandemDevices.BitFriendly(), "friendly");
    bits = TandemDevices.Word(bits, flags, TandemDevices.BitExposed(), "exposed");
    bits = TandemDevices.Word(bits, flags, TandemDevices.BitBreached(), "breached");
    bits = TandemDevices.Word(bits, flags, TandemDevices.BitGlitching(), "glitching");
    bits = TandemDevices.Word(bits, flags, TandemDevices.BitPaused(), "paused");
    bits = TandemDevices.Word(bits, flags, TandemDevices.BitIndestructible(), "indestructible");
    bits = TandemDevices.Word(bits, flags, TandemDevices.BitInvulnerable(), "invulnerable");
    if Equals(bits, "") {
      bits = "plain";
    }
    return s"\(power), \(bits), value \(value)";
  }

  private static func Word(bits: String, flags: Int32, bit: Int32, word: String) -> String {
    if !TandemDevices.Has(flags, bit) {
      return bits;
    }
    return Equals(bits, "") ? word : s"\(bits)+\(word)";
  }

  // One look at a device's state: what changed since the last one, whose
  // doing it is, and what to say of it. touched: its state just handled an
  // action (else: its turn among the devices around us).
  private func Look(device: ref<TandemDevice>, now: Float, touched: Bool) -> Void {
    // Just streamed in: its state settles first.
    if device.attached && !device.seen && now - device.since < 0.5 {
      return;
    }
    let ps = this.StateOf(device);
    if !IsDefined(ps) {
      return;
    }
    if !this.m_recording {
      this.KeepFriendly(device, ps, false);
    }
    let status = TandemDevices.StatusOf(ps);
    let flags = this.SeenFlagsOf(device, ps, now);
    let value = this.SeenValueOf(device, ps);
    if !device.seen {
      device.seen = true;
      // Streamed in glitching: its entity shows nothing of it (no resolve
      // does): the look the game gives a glitch, again.
      if device.attached && TandemDevices.Has(TandemDevices.FlagsOf(ps), TandemDevices.BitGlitching()) && this.Quest(ps, n"QuestStartGlitch") {
        this.LogSome(s"devices: \(TandemDevices.Name(device)) came into our world glitching: its look again");
      }
      device.status = status;
      device.flags = flags;
      device.value = value;
      if this.m_host {
        if device.known {
          // A guest made it something before our game had it: now it does.
          if !this.IsWanted(device, status, flags, value) {
            this.Apply(device, ps, device.wantStatus, device.wantFlags, device.wantValue, true, 0u);
            device.settleUntil = now + 1.0;
          }
          device.known = false;
        } else if touched {
          // An action on a device we never looked at (a quest's, far from
          // us): what it was before is unknown, so the session hears what
          // it is now, changed or not.
          TandemNative.ReportDevice(device.entity, device.cls, status, flags, value, this.m_you);
        }
        return;
      }
      // Our own state, put back when we leave (PutBack): read until the
      // host's word changed it. A device streamed in again keeps its state
      // object (the host's word, once kept): read again, our own was lost
      // and nothing was put back (from fa3f5e03's fresh look).
      if !device.kept {
        device.ownStatus = status;
        device.ownFlags = TandemDeviceNative.OwnFlags(TandemDevices.Automatic(ps), flags);
        device.ownValue = value;
        this.KeepOwnAttitude(device, ps);
      }
      if !device.known {
        // What is it in the session? (Answered only when it differs.)
        TandemNative.AskDevice(device.entity, device.cls, status, flags, value);
      } else if !this.IsWanted(device, status, flags, value) {
        this.LogSome(s"devices: \(TandemDevices.Name(device)) came into our world as the session's: \(TandemDevices.Describe(device.wantStatus, device.wantFlags, device.wantValue))");
        this.Follow(device, ps, now, true);
      }
      return;
    }
    // Host: the answer to a guest's request is due (changed or not).
    if this.m_host && device.answerAt > 0.0 {
      if now < device.answerAt {
        return;
      }
      device.answerAt = 0.0;
      device.status = status;
      device.flags = flags;
      device.value = value;
      TandemNative.ReportDevice(device.entity, device.cls, status, flags, value, device.by);
      TandemNative.Log(s"devices: \(TandemDevices.Name(device)) after player \(device.by)'s request: \(TandemDevices.Describe(status, flags, value))");
      device.by = 0u;
      return;
    }
    let changed = status != device.status || flags != device.flags || value != device.value;
    if !changed {
      // Guest: still not what the host says (the game refused, an action
      // was lost): again, a few times, then it stays as it is.
      // Not while our own hack plays on it (its glitch is ours: the host's
      // copy plays it too, and its word says so).
      if !this.m_host && device.known && now >= device.settleUntil && now >= device.nextTry && device.tries < 3 && !this.OurHackHolds(device, now) && !this.IsWanted(device, status, flags, value) && !this.ClosedItself(device, ps, flags) && !TandemLifts.OnItsWay(ps) {
        device.tries += 1;
        device.nextTry = now + 2.0;
        if device.tries == 3 {
          TandemNative.Log(s"devices: \(TandemDevices.Name(device)) will not become what the host has (\(TandemDevices.Describe(device.wantStatus, device.wantFlags, device.wantValue))): ours stays \(TandemDevices.Describe(status, flags, value))");
          TandemDegraded.Fallback("device not matched", s"\(TandemDevices.Name(device)) will not become what the host has: ours stays as it is");
        }
        this.Follow(device, ps, now, true);
      }
      return;
    }
    let last = device.flags;
    if this.m_host && device.attached && now >= device.settleUntil {
      // (before its floor is told: the others' cabins are put there too)
      this.Lifts().TellJump(device.entity, ps, device.value, value, this.m_you);
    }
    let lockOnly = !this.m_host && this.LockOnly(device, ps, status, flags, value);
    device.status = status;
    device.flags = flags;
    device.value = value;
    if this.m_host {
      if now < device.settleUntil {
        return;
      }
      // What another player's hack our copy plays does is that player's.
      let by = this.ReplayBy(device, now);
      if by == 0u {
        by = this.m_you;
      }
      device.hackedBy = by;
      TandemNative.ReportDevice(device.entity, device.cls, status, flags, value, by);
      this.LogSome(s"devices: \(TandemDevices.Name(device)) is now \(TandemDevices.Describe(status, flags, value))");
      return;
    }
    if device.known && this.IsWanted(device, status, flags, value) {
      device.tries = 0;
      return; // it became what the host says
    }
    if now < device.settleUntil {
      return; // on its way there
    }
    // An alarm is raised by whoever is seen and called off by the host
    // only: ours going quiet on its own is put back by the next look.
    if device.known && value < device.wantValue && IsDefined(ps as SecuritySystemControllerPS) {
      device.tries = 0;
      return;
    }
    // An automatic door that shut by itself (nobody in our doorway): its
    // closing is ours alone, the host's copy shuts on its own.
    if this.ClosedItself(device, ps, flags) {
      device.tries = 0;
      return;
    }
    device.kept = true;
    // What another player's hack our copy plays does to it (its glitch, a
    // trap's switch, a fuse box gone): that hack's, which the host's copy
    // plays too. Not ours to ask of the host.
    if this.ReplayBy(device, now) != 0u {
      return;
    }
    // A quest interaction's: the host's game does it on its own copy, or
    // says it is ours (Release, below).
    if now < device.heldUntil {
      device.heldChanged = true;
      return;
    }
    // A lift's door locked or unlocked by our own lift: the host's lift does its
    // own; ours goes back to the host's word if it differs still in 2 s.
    if lockOnly {
      device.nextTry = now + 2.0;
      if !device.known {
        // (Answered only when the host's differs.)
        TandemNative.AskDevice(device.entity, device.cls, status, flags, value);
      }
      return;
    }
    // Our V's doing (or our game's own: a door closing itself): the host
    // hears what it is here now, and answers for everyone.
    device.hackedBy = this.m_you;
    // Not the glitch of a hack our copy played that just ended (core
    // devices::ToldFlags): told, the host's copy glitched again for good.
    let ended = device.hackUntil > 0.0 ? now - device.hackUntil : -1.0;
    TandemNative.UseDevice(device.entity, device.cls, status, TandemDeviceNative.ToldFlags(TandemDevices.LiftDoorTold(ps, flags, device.known ? device.wantFlags : last), ended), value);
    // The host's answer first (0.25 s, 1.5 s for a blast): our copy is not
    // put back to its last word meanwhile (a guest's own screen glitch was,
    // at the next look: pair-device-glitch, pair-device-steam, b32).
    device.nextTry = now + 2.0;
    this.LogSome(s"devices: \(TandemDevices.Name(device)) changed here (\(TandemDevices.Describe(status, flags, value))): asked of the host");
  }

  // A lift's doors lock as it leaves a floor and unlock as it comes, by each
  // game's own lift (ElevatorFloorTerminalControllerPS, LockConnectedDoors), and
  // at times blink locked with no ride (why is not known): the floor is synced,
  // the doors follow. Told as our V's doing, a blink of ours locked the host's
  // door, its word locked ours, and the next change unlocked both: for minutes
  // (510e7c19b8d96c88, 2027-01-01).
  // What the host is told of such a door: its lock as the host's word has it.
  public static func LiftDoorTold(ps: ref<ScriptableDeviceComponentPS>, flags: Int32, word: Int32) -> Int32 {
    let door = ps as DoorControllerPS;
    if !IsDefined(door) || !door.IsLiftDoor() {
      return flags;
    }
    let locked = TandemDevices.BitLocked();
    return TandemDevices.Has(word, locked) ? TandemDevices.With(flags, locked) : TandemDevices.Without(flags, locked);
  }

  // Guest: a lift's door changed (its last look still in `device`) in its lock
  // and nothing else.
  private func LockOnly(device: ref<TandemDevice>, ps: ref<ScriptableDeviceComponentPS>, status: Int32, flags: Int32, value: Int32) -> Bool {
    let door = ps as DoorControllerPS;
    if !IsDefined(door) || !door.IsLiftDoor() {
      return false;
    }
    if device.known {
      return this.IsWanted(device, status, TandemDevices.LiftDoorTold(ps, flags, device.wantFlags), value);
    }
    return status == device.status && value == device.value && TandemDevices.LiftDoorTold(ps, flags, device.flags) == device.flags;
  }

  // A line per change is too many in a firefight: a hundred a minute (a
  // hundred for the game's whole run left every later change unsaid, and a
  // partner game's scenarios waiting for theirs, 2026-11-28).
  private func LogSome(text: String) -> Void {
    let now = this.Now();
    if now - this.m_loggedSince >= 60.0 || now < this.m_loggedSince {
      this.m_loggedSince = now;
      this.m_logged = 0;
    }
    if this.m_logged < 100 {
      this.m_logged += 1;
      TandemNative.Log(text);
    }
  }

  // Guest: an automatic door ours closed by itself, the host's word still
  // open (devices::ClosesItself).
  private func ClosedItself(device: ref<TandemDevice>, ps: ref<ScriptableDeviceComponentPS>, flags: Int32) -> Bool {
    return device.known && TandemDeviceNative.ClosesItself(TandemDevices.Automatic(ps), flags, device.wantFlags);
  }

  // A door that opens itself for who comes near (EDoorType.AUTOMATIC).
  private static func Automatic(ps: ref<ScriptableDeviceComponentPS>) -> Bool {
    let door = ps as DoorControllerPS;
    return IsDefined(door) && Equals(door.GetDoorType(), EDoorType.AUTOMATIC);
  }

  private func IsWanted(device: ref<TandemDevice>, status: Int32, flags: Int32, value: Int32) -> Bool {
    let exposedByDefault = NetworkSystem.QuickHacksExposedByDefault(this.GetGameInstance());
    // A lift ours has at rest cannot be held where the host's quest holds
    // its own (its cabin arrived first): its floor says the rest.
    let canPause = true;
    let ps = this.StateOf(device);
    let lift = IsDefined(ps) ? ps as LiftControllerPS : null;
    if IsDefined(lift) {
      canPause = TandemDeviceNative.LiftRides(EnumInt(lift.GetMovementState()));
    }
    return status == device.wantStatus && value == device.wantValue && TandemDeviceNative.Matches(flags, device.wantFlags, exposedByDefault, canPause);
  }

  // Guest: our copy to what the host says (and back to our own when the
  // session ends).
  private func Follow(device: ref<TandemDevice>, ps: ref<ScriptableDeviceComponentPS>, now: Float, quiet: Bool) -> Void {
    device.kept = true;
    // A glitch our copy's hack held to its end is not started again.
    let want = device.wantFlags;
    if this.SeenFlagsOf(device, ps, now) != TandemDevices.FlagsOf(ps) {
      want = TandemDevices.Without(want, TandemDevices.BitGlitching());
    }
    this.Apply(device, ps, device.wantStatus, want, device.wantValue, quiet, 0u);
    device.settleUntil = now + 1.0;
  }

  // ---- a device's quickhack, on every copy (devices.md) ----

  // Our copy's state bits as our look takes them (guest): glitching still,
  // after the hack it played ended on its own timer, while the session's
  // word does (core devices::SeenFlags).
  private func SeenFlagsOf(device: ref<TandemDevice>, ps: ref<ScriptableDeviceComponentPS>, now: Float) -> Int32 {
    let flags = TandemDevices.FlagsOf(ps);
    if this.m_host || device.hackUntil <= 0.0 || now < device.hackUntil {
      return flags;
    }
    return TandemDeviceNative.SeenFlags(flags, device.known, device.wantFlags, now - device.hackUntil);
  }

  // Our own V's hack plays on our copy (for a moment after its end too).
  private func OurHackHolds(device: ref<TandemDevice>, now: Float) -> Bool {
    return device.hackBy == this.m_you && device.hackUntil > 0.0 && now <= device.hackUntil + 2.0;
  }

  // The other player whose hack our copy plays, for a moment after its end
  // too (what it does to the device is theirs); 0: none.
  private func ReplayBy(device: ref<TandemDevice>, now: Float) -> Uint32 {
    if device.hackBy == 0u || device.hackBy == this.m_you || now > device.hackUntil + 2.0 {
      return 0u;
    }
    return device.hackBy;
  }

  // The other player whose hack our copy of this device plays now (0:
  // none): what the hack makes it do is that player's game's to say (a
  // vending machine's free cans, Loot.reds).
  public static func ReplayedBy(game: GameInstance, entity: EntityID) -> Uint32 {
    let devices = TandemDevices.Get(game);
    if !IsDefined(devices) {
      return 0u;
    }
    for device in devices.m_devices {
      if device.entity == entity && devices.ReplayBy(device, devices.m_now) != 0u {
        return device.hackBy;
      }
    }
    return 0u;
  }

  // script logic: the words of a log line
  private static func HackName(kind: Int32) -> String {
    switch kind {
      case 0:
        return "distraction";
      case 1:
        return "screen glitch";
      case 2:
        return "overload";
      case 3:
        return "activation";
      case 4:
        return "blast";
      case 5:
        return "noise";
      default:
        return s"hack \(kind)";
    }
  }

  // A quickhack's kind (DeviceNatives.reds), by the game's action it is;
  // -1: none we play on the others' copies (what the rest make of a device
  // is its state's). From any thread: it only reads.
  public static func HackKindOf(action: ref<ScriptableDeviceAction>) -> Int32 {
    if IsDefined(action as QuickHackDistraction) {
      return 0;
    }
    if IsDefined(action as GlitchScreen) {
      return 1;
    }
    if IsDefined(action as OverloadDevice) {
      return 2;
    }
    if IsDefined(action as ActivateDevice) {
      return 3;
    }
    if IsDefined(action as QuickHackAoeDamage) {
      return 4;
    }
    if IsDefined(action as QuickHackHighPitchNoise) {
      return 5;
    }
    return -1;
  }

  // A device's state just started an action (its Notify), from any thread:
  // our V's quickhack of a kind we play (its executor our V: a replay's is
  // a puppet, a quest's nobody), queued for the tick (Hacks).
  public static func QueueHack(ps: ref<ScriptableDeviceComponentPS>, action: ref<ScriptableDeviceAction>) -> Void {
    if !IsDefined(action) || !TandemNative.IsStarted() || !TandemDevices.Follows(ps) {
      return;
    }
    let kind = TandemDevices.HackKindOf(action);
    let executor = action.GetExecutor();
    if !TandemDeviceNative.TellsHack(kind, action.IsStarted(), IsDefined(executor) && executor.IsPlayer()) {
      return;
    }
    let program = kind == 1 ? action.GetAttachedProgramTweakDBID() : TDBID.None();
    TandemDeviceNative.QueueOurHack(PersistentID.ExtractEntityID(ps.GetID()), ps.GetClassName(), kind, action.GetObjectActionID(), program, action.GetDurationValue());
  }

  // Every tick of a session: our V's hacks (the game played them here) to
  // the session; the other players', played on our copy.
  private func Hacks(now: Float) -> Void {
    let ours = TandemDeviceNative.TakeOurHacks();
    for hack in ours {
      let device = this.Track(hack.entity, hack.cls);
      // An overload's or an activation's end is the same action again, at
      // no length (OnDelayedActionEvent), a distraction's at its full
      // length as it runs out: the end of ours, not another.
      let ending = TandemDeviceNative.OurHackEnds(hack.seconds, device.hackBy == this.m_you ? device.hackUntil : 0.0, now);
      if !ending {
        device.hackBy = this.m_you;
        device.hackUntil = now + hack.seconds;
        device.hackedBy = this.m_you;
        TandemDeviceNative.SendHack(hack.entity, hack.cls, hack.kind, hack.action, hack.program, hack.seconds);
        this.LogSome(s"devices: \(TandemDevices.Name(device)) hacked by our V (\(TandemDevices.HackName(hack.kind)), \(hack.seconds) s): told");
      }
    }
    let theirs = TandemDeviceNative.TakeHacks();
    for hack in theirs {
      this.PlayHack(hack, now);
    }
  }

  // Another player's hack, on our copy: the game's own action, from the
  // hacker's puppet, for what is left of it (its look, its sound, its end
  // with the hacker's; its stimulus for the NPCs our game runs). Its cost,
  // XP and heat were the hacker's game's: an action executed on a state
  // pays and gives nothing. Not in our world: its state follows the
  // session's word. A copy playing a hack still plays no other.
  private func PlayHack(hack: TandemDeviceHack, now: Float) -> Void {
    let game = this.GetGameInstance();
    let device = this.Track(hack.entity, hack.cls);
    let body = GameInstance.FindEntityByID(game, hack.entity) as Device;
    let ps = this.StateOf(device);
    let playing = device.hackUntil > now ? device.hackUntil - now : 0.0;
    let verdict = TandemDeviceNative.ReplayOf(IsDefined(body) && IsDefined(ps), playing);
    let what = s"player \(hack.player)'s \(TandemDevices.HackName(hack.kind))";
    if verdict == 1 {
      TandemNative.LogDebug(s"devices: \(TandemDevices.Name(device)): \(what), not in our world: its state follows");
      if this.Idle(device) {
        this.Drop(device);
      }
      return;
    }
    if verdict == 2 {
      this.LogSome(s"devices: \(TandemDevices.Name(device)) plays player \(device.hackBy)'s hack still: \(what) not played");
      return;
    }
    let action = TandemDevices.HackAction(ps, hack.kind, hack.action, hack.program, hack.left);
    if !IsDefined(action) {
      TandemDegraded.Fallback("device hack not played", s"\(TandemDevices.Name(device)): \(what) has no action here");
      return;
    }
    let puppet = TandemNpcs.PuppetOf(game, hack.player);
    if IsDefined(puppet) {
      action.SetExecutor(puppet);
    } else {
      TandemDegraded.Fallback("device hack unattributed", s"\(TandemDevices.Name(device)): \(what) played with no puppet of theirs here");
    }
    if !device.seen {
      device.seen = true;
      device.status = TandemDevices.StatusOf(ps);
      device.flags = TandemDevices.FlagsOf(ps);
      device.value = TandemDevices.ValueOf(ps);
      // Our own state too (as Look, OnHostWord): the hack's change keeps
      // the device, and the session's end put back 0/0/0 (ForceOFF, every
      // bit cleared) where nothing had read it (pass 5, 2026-12-15).
      if !device.kept {
        device.ownStatus = device.status;
        device.ownFlags = TandemDeviceNative.OwnFlags(TandemDevices.Automatic(ps), device.flags);
        device.ownValue = device.value;
        this.KeepOwnAttitude(device, ps);
      }
    }
    device.hackBy = hack.player;
    device.hackUntil = now + hack.left;
    device.hackKind = hack.kind;
    device.markUntil = now + MaxF(hack.left, TandemDeviceNative.HackMarkLeast());
    device.hackedBy = hack.player;
    device.settleUntil = now + 0.5;
    if this.m_host {
      // What it makes of our copy, said in the hacker's name.
      device.by = hack.player;
      device.answerAt = device.settleUntil;
    } else {
      // A guest: what the hack makes of our copy is the session's, put back
      // as our own save had it when the session ends (End, PutBack: nothing
      // when it is the same). Its change, absorbed while settling and then
      // the host's word, left `kept` off: a spent trap or a blown radio
      // stayed in our own world, and its next save (pass 6).
      device.kept = true;
    }
    let said = s"devices: \(TandemDevices.Name(device)) plays \(what) (\(hack.left) s of \(hack.seconds)), from \(IsDefined(puppet) ? "its puppet" : "nobody")";
    this.RunHack(device, ps, action, hack.kind, now, now + hack.left, said);
  }

  // A hack's action on our copy (another player's, or a test's of ours),
  // played without the quickhack wheel's hover: when its kind brings NPCs
  // to look (core devices::PrimeSeconds), the device's willing
  // investigators are listed as that hover lists them, and the action runs
  // (RunPrimed, a moment later). Vanilla's NPCs walk to a distraction only
  // if the device lists them (ShouldStimBeProcessed): none of the 4 NPCs by
  // a vending machine moved, on either game (b30, b32, and 8 m off with the
  // wheel's hover event sent, 2026-12-05: nothing listed).
  private func RunHack(device: ref<TandemDevice>, ps: ref<ScriptableDeviceComponentPS>, action: ref<ScriptableDeviceAction>, kind: Int32, now: Float, until: Float, said: String) -> Void {
    let wait = this.m_you != 0u ? TandemDeviceNative.PrimeSeconds(kind, until - now) : 0.0;
    if wait <= 0.0 {
      ps.ExecutePSAction(action, ps);
      if StrLen(said) > 0 {
        this.LogSome(said);
      }
      return;
    }
    let primed = new TandemPrimedHack();
    primed.entity = device.entity;
    primed.name = TandemDevices.Name(device);
    primed.ps = ps;
    primed.action = action;
    primed.at = now + wait;
    primed.until = until;
    primed.said = said;
    ArrayPush(this.m_primed, primed);
  }

  // The hacks due: their investigators listed, the action run for what is
  // left of it, and who will come said (willing investigators; a proxy
  // among them comes on its owner's game).
  private func RunPrimed(now: Float) -> Void {
    let i = 0;
    while i < ArraySize(this.m_primed) {
      let primed = this.m_primed[i];
      if now < primed.at {
        i += 1;
      } else {
        ArrayErase(this.m_primed, i);
        let body = GameInstance.FindEntityByID(this.GetGameInstance(), primed.entity) as Device;
        let range = IsDefined(body) ? body.GetAreaEffectStimRangeByAction(primed.action) : -1.0;
        let near = this.ListInvestigators(primed.ps, body, range);
        primed.action.SetDurationValue(MaxF(primed.until - now, TandemDeviceNative.HackLeast()));
        primed.ps.ExecutePSAction(primed.action, primed.ps);
        let willing = primed.ps.GetWillingInvestigators();
        let ours = 0;
        for id in willing {
          if !TandemPresence.IsNpcProxy(id) {
            ours += 1;
            ArrayPush(primed.listed, id);
          }
        }
        if StrLen(primed.said) > 0 {
          this.LogSome(primed.said);
        }
        TandemNative.Log(s"devices: \(primed.name) lists \(ArraySize(willing)) willing investigator(s), \(ours) of our game's (its stimulus reaches \(range) m, \(near) NPC(s) within it)");
        if ours > 0 {
          primed.ran = now;
          primed.at = now + TandemDevices.LookersEarly();
          ArrayPush(this.m_looking, primed);
        }
      }
    }
  }

  // Seconds after a lure's action ran that its investigators are looked at
  // again: the NPCs it called turn and look within 2 s, set off within 6
  // (pair-device-distract, 2026-12-05).
  public static func LookersAfter() -> Float { return 8.0; }

  // ... and first while the squad's one Investigate ticket is decided: the
  // NPCs that went set off about 5 s after the action, those that stood
  // looked from there then (2026-12-06).
  public static func LookersEarly() -> Float { return 3.0; }

  // A lure's investigators of our game, LookersAfter its action ran: how
  // many took it up (their reaction DeviceInvestigate) and how near they
  // came; each one's reaction, its high-level state and its distance in
  // the debug log, there also LookersEarly after it. Whether the device's investigation spot was free and
  // whether an NPC holds it (IsInvestigated): where a walk that never
  // starts stopped (pair-device-distract-guest: the host's 2 NPCs voiced
  // their investigation and stood, 2026-12-05).
  private func LookersReport(now: Float) -> Void {
    let game = this.GetGameInstance();
    let i = 0;
    while i < ArraySize(this.m_looking) {
      let looking = this.m_looking[i];
      let last = looking.looks > 0;
      if now < looking.at {
        if last {
          this.WatchWalks(looking, now);
        }
        i += 1;
      } else {
        if last {
          ArrayErase(this.m_looking, i);
        } else {
          looking.looks += 1;
          looking.at = looking.ran + TandemDevices.LookersAfter();
          i += 1;
        }
        let after = now - looking.ran;
        let body = GameInstance.FindEntityByID(game, looking.entity) as Device;
        if IsDefined(body) {
          let at = body.GetWorldPosition();
          let spot = TandemDevices.InvestigationSpot(body);
          let taken = 0;
          let near = 0.0;
          for id in looking.listed {
            let npc = GameInstance.FindEntityByID(game, id) as ScriptedPuppet;
            let react = IsDefined(npc) ? npc.GetStimReactionComponent() : null;
            if IsDefined(react) {
              let active = react.GetActiveReactionData();
              let desired = react.GetDesiredReactionData();
              let doing = IsDefined(active) ? EnumValueToString("gamedataOutput", Cast<Int64>(EnumInt(active.reactionBehaviorName))) : "none";
              let wants = IsDefined(desired) ? EnumValueToString("gamedataOutput", Cast<Int64>(EnumInt(desired.reactionBehaviorName))) : "none";
              let far = Vector4.Distance(npc.GetWorldPosition(), at);
              if npc.IsInvestigating() {
                taken += 1;
              }
              near = near == 0.0 ? far : MinF(near, far);
              TandemNative.LogDebug(s"devices: \(looking.name) \(after) s on, investigator \(EntityID.ToDebugStringDecimal(id)): reaction \(doing) (wanted \(wants)), \(EnumValueToString("gamedataNPCHighLevelState", Cast<Int64>(EnumInt(npc.GetHighLevelStateFromBlackboard())))), \(far) m off, a walk of \(TandemDevices.WalkLength(game, npc.GetWorldPosition(), spot)) m to its spot (-1: none); \(TandemDevices.StimSourceReport(npc, at, IsDefined(active) ? active : desired)); \(TandemDevices.LookerReport(npc, at))");
            }
          }
          if last {
            TandemNative.Log(s"devices: \(looking.name) \(TandemDevices.LookersAfter()) s on: \(taken) of our \(ArraySize(looking.listed)) investigator(s) on it, the nearest \(near) m off; investigated \(body.IsInvestigated()), a free investigation spot \(body.HasFreeWorkspotForInvestigation()) (of \(body.GetNumberOfWorkpotsForAIAction(gamedataWorkspotActionType.DeviceInvestigation)))");
          }
        }
      }
    }
  }

  // Every frame between a lure's two looks (LookersEarly to LookersAfter),
  // each of our investigators' walk as its movement policies tell it, in
  // the debug log when it changes: the walk the tree starts after its look
  // (MoveToStimSourceInvestigate, about 5.6 s on) ends on DestinationReached
  // (0.1 m or less left, not moving, its destination calculated or its
  // move evaluated; checked every 0.5 s), and on the host it ended there at
  // once though the stim source had a path (research §13.205): whether the
  // move was up, its path found or failed, what held it.
  private func WatchWalks(looking: ref<TandemPrimedHack>, now: Float) -> Void {
    let game = this.GetGameInstance();
    while ArraySize(looking.walks) < ArraySize(looking.listed) {
      ArrayPush(looking.walks, "");
    }
    let k = 0;
    while k < ArraySize(looking.listed) {
      let id = looking.listed[k];
      let npc = GameInstance.FindEntityByID(game, id) as ScriptedPuppet;
      let state = IsDefined(npc) ? TandemDevices.WalkState(npc) : "";
      let before = looking.walks[k];
      if StrLen(state) > 0 && NotEquals(state, before) {
        looking.walks[k] = state;
        TandemNative.LogDebug(s"devices: \(looking.name) \(now - looking.ran) s on, investigator \(EntityID.ToDebugStringDecimal(id)) walks: \(state); \(TandemDevices.WalkNumbers(npc))");
      }
      k += 1;
    }
  }

  // An NPC's move as its movement policies say (empty: no reaction).
  public static func WalkState(npc: ref<ScriptedPuppet>) -> String {
    let react = npc.GetStimReactionComponent();
    let active = IsDefined(react) ? react.GetActiveReactionData() : null;
    if !IsDefined(active) {
      return "";
    }
    let doing = EnumValueToString("gamedataOutput", Cast<Int64>(EnumInt(active.reactionBehaviorName)));
    let policies = npc.GetMovePolicesComponent();
    if !IsDefined(policies) {
      return s"\(doing), no movement policies";
    }
    let top = policies.GetTopPolicies();
    if !IsDefined(top) {
      return s"\(doing), no move";
    }
    let action = EnumValueToString("moveLocomotionAction", Cast<Int64>(EnumInt(policies.GetCurrentLocomotionAction())));
    return s"\(doing), a move \(EnumValueToString("moveMovementType", Cast<Int64>(EnumInt(top.GetMovementType())))): evaluated \(policies.IsTopPolicyEvaluated()), destination calculated \(policies.IsDestinationCalculated()), pathfinding failed \(policies.IsPathfindingFailed()), idle \(policies.IsInIdle()), paused by a collision \(policies.IsPausedByDynamicCollision()), held to a restricted area \(policies.IsConstrainedByRestrictedArea()), line of sight failed \(policies.HasLineOfSightFailed()), on an off-mesh link \(policies.IsOnOffMeshLink()), locomotion \(action)";
  }

  // Where that move goes and from where: the distance left, its destination
  // against the reaction's stim source and the NPC, and the NPC's top
  // hostile threat (the move's cost circle, avoidThreatRange 9 m).
  public static func WalkNumbers(npc: ref<ScriptedPuppet>) -> String {
    let here = npc.GetWorldPosition();
    let react = npc.GetStimReactionComponent();
    let active = IsDefined(react) ? react.GetActiveReactionData() : null;
    let source = IsDefined(active) ? active.stimSource : here;
    let words = s"\(Vector4.Distance(source, here)) m from its stim source";
    let policies = npc.GetMovePolicesComponent();
    if IsDefined(policies) {
      let to = policies.GetDestination();
      words += s", \(policies.GetDistanceToDestination()) m left, its destination \(Vector4.Distance(to, source)) m from the stim source and \(Vector4.Distance(to, here)) m from it";
      if policies.IsPathfindingFailed() {
        words += s", on the move within 6 m of the stim source:\(TandemDevices.MoversNear(npc, source))";
      }
    }
    let tracker = npc.GetTargetTrackerComponent();
    let threat: TrackedLocation; // assigned on every path
    let entity: wref<Entity> = null;
    if IsDefined(tracker) && tracker.GetTopHostileThreat(false, threat) {
      entity = threat.entity;
    }
    if IsDefined(entity) {
      words += s", its top hostile threat \(EntityID.ToDebugStringDecimal(entity.GetEntityID())) \(Vector4.Distance(entity.GetWorldPosition(), here)) m off";
    } else {
      words += ", no hostile threat";
    }
    return words;
  }

  // The other NPCs within 6 m of `at` whose movement policies hold a move
  // that is not idle: a mover's path holds its lane's navmesh polygons
  // reserved, which another's path query leaves out (research §13.205).
  public static func MoversNear(npc: ref<ScriptedPuppet>, at: Vector4) -> String {
    let words = "";
    let others = npc.GetNPCsAroundObject(15.0);
    for other in others {
      let policies = IsDefined(other) && other.GetEntityID() != npc.GetEntityID() ? other.GetMovePolicesComponent() : null;
      let top = IsDefined(policies) ? policies.GetTopPolicies() : null;
      if IsDefined(top) && !policies.IsInIdle() {
        let far = Vector4.Distance(other.GetWorldPosition(), at);
        if far < 6.0 {
          words += s" \(EntityID.ToDebugStringDecimal(other.GetEntityID())) \(far) m off";
        }
      }
    }
    return StrLen(words) > 0 ? words : " none";
  }

  // One investigator's side of a walk to the device at `at`: its
  // behaviour's StimTarget and CustomWorldPosition (where it would walk,
  // SetDeviceInvestigationData), its squad (members, how many of them
  // proxies, who holds the squad's one Investigate ticket, Tickets.Investigate:
  // the member closest to the stim target, research §13.205), and each
  // member as that ticket's choice reads it (SquadMember).
  public static func LookerReport(npc: ref<ScriptedPuppet>, at: Vector4) -> String {
    let words = "no behaviour context";
    let context: ScriptExecutionContext; // assigned on every path
    if AIHumanComponent.GetScriptContext(npc, context) {
      let target = ScriptExecutionContext.GetArgumentObject(context, n"StimTarget");
      let spot = ScriptExecutionContext.GetArgumentVector(context, n"CustomWorldPosition");
      words = s"stim target \(IsDefined(target) ? EntityID.ToDebugStringDecimal(target.GetEntityID()) : "none"), its walk's end \(Vector4.Distance(spot, at)) m from the device";
    }
    let squad: ref<SquadScriptInterface>;
    if !AISquadHelper.GetSquadMemberInterface(npc, squad) || !IsDefined(squad) {
      return s"\(words), no squad";
    }
    let members = squad.ListMembersWeak();
    let proxies = 0;
    let holders = "";
    let each = "";
    for member in members {
      let entity = member as Entity;
      if IsDefined(entity) {
        if TandemPresence.IsNpcProxy(entity.GetEntityID()) {
          proxies += 1;
        }
        let holds = squad.HasOrderBySquadAction(n"Investigate", entity);
        if holds {
          holders += s" \(EntityID.ToDebugStringDecimal(entity.GetEntityID()))";
        }
        each += s"; \(TandemDevices.SquadMember(entity as ScriptedPuppet, holds))";
      }
    }
    let open = squad.IsSquadActionOpen(n"Investigate", npc);
    return s"\(words), squad \(NameToString(squad.GetName())) of \(ArraySize(members)) (\(proxies) proxies), Investigate open \(open), held by\(StrLen(holders) > 0 ? holders : " nobody")\(each)";
  }

  // A squad member as the Investigate ticket's choice reads it: what runs
  // it (ours, a proxy, a remote V's puppet), its behaviour's StimTarget and
  // its distance to it (SquadClosestToStimTarget, AITicketCondition
  // .CheckDistanceRelationToTarget), its reaction, the order if it holds it.
  public static func SquadMember(member: ref<ScriptedPuppet>, holds: Bool) -> String {
    if !IsDefined(member) {
      return "not a puppet";
    }
    let id = member.GetEntityID();
    let kind = TandemPresence.IsNpcProxy(id) ? "proxy" : TandemPresence.IsPuppet(id) ? "puppet" : "ours";
    let target = "no context";
    let context: ScriptExecutionContext; // assigned on every path
    if AIHumanComponent.GetScriptContext(member, context) {
      let object = ScriptExecutionContext.GetArgumentObject(context, n"StimTarget");
      let here = member.GetWorldPosition();
      let there = IsDefined(object) ? object.GetWorldPosition() : here;
      target = IsDefined(object) ? s"target \(EntityID.ToDebugStringDecimal(object.GetEntityID())) \(Vector4.Distance(here, there)) m off" : "no target";
    }
    let react = member.GetStimReactionComponent();
    let active = IsDefined(react) ? react.GetActiveReactionData() : null;
    let doing = IsDefined(active) ? EnumValueToString("gamedataOutput", Cast<Int64>(EnumInt(active.reactionBehaviorName))) : "none";
    return s"\(EntityID.ToDebugStringDecimal(id)) \(kind), \(target), reaction \(doing)\(holds ? ", holds Investigate" : "")";
  }

  // Where a lure's investigator walks to: the device's first investigation
  // spot (Device.GetNodePosition with no node: the navmesh points before
  // its navQuery slots, the stimulus's investigationSpots,
  // TriggerArreaEffectDistraction), else the device itself.
  public static func InvestigationSpot(body: ref<Device>) -> Vector4 {
    if !IsDefined(body) {
      return Vector4(0.0, 0.0, 0.0, 1.0);
    }
    let spots = body.GetNodePosition();
    return ArraySize(spots) > 0 ? spots[0] : body.GetWorldPosition();
  }

  // Where a reaction sends its NPC: its stimSource (the behaviour's
  // StimSource, ReactionManagerTask.UpdateArguments, final.reds (2.50):471190;
  // the tree's MoveToStimSourceInvestigate walks there, tolerance 0),
  // which GetStimSource (69313) took as the stimulus's movePositions point
  // nearest the NPC with a CalculatePathForCharacter path, else the
  // stimulus's own position: how far it is from the NPC and the device, the
  // walk to it as that call finds it now (-1: none), and how many
  // investigation spots the stimulus carried (research §13.205).
  public static func StimSourceReport(npc: ref<ScriptedPuppet>, at: Vector4, data: ref<AIReactionData>) -> String {
    if !IsDefined(data) {
      return "no reaction data";
    }
    let here = npc.GetWorldPosition();
    let source = data.stimSource;
    let walk = -1.0;
    if Equals(TandemThreats.NavReady(npc), "") {
      let path = GameInstance.GetAINavigationSystem(npc.GetGame()).CalculatePathForCharacter(here, source, 0.0, npc);
      walk = IsDefined(path) ? path.CalculateLength() : -1.0;
    }
    let spots = data.stimInvestigateData.investigationSpots;
    return s"stim source \(Vector4.Distance(source, here)) m from it, \(Vector4.Distance(source, at)) m from the device (\(source.X) \(source.Y) \(source.Z)), its walk \(walk) m, \(ArraySize(spots)) spot(s) in the stimulus";
  }

  // An NPC's walk to `to` on the human navmesh: its length, or -1 for none.
  public static func WalkLength(game: GameInstance, from: Vector4, to: Vector4) -> Float {
    let path = GameInstance.GetNavigationSystem(game).CalculatePathOnlyHumanNavmesh(from, to, NavGenAgentSize.Human, 1.0);
    if !IsDefined(path) {
      return -1.0;
    }
    let points = path.path;
    return ArraySize(points) > 0 ? path.CalculateLength() : -1.0;
  }

  // A crowd's spots `far` m from the device along `way`, 2 m apart: each on
  // the navmesh, nobody within 1.5 m of it, and a walk from it to the
  // device's investigation spot `goal` hardly longer than the straight line
  // (1.3 times it, and 1 m), not round a wall through a door, and not
  // within 2.5 m of one of `doors` (a lift's: its passengers step out
  // across that landing, and a mover's lane there drops the walk, research
  // §13.205); none when any spot fails.
  public static func CrowdSpots(body: ref<GameObject>, way: Vector4, far: Float, count: Int32, goal: Vector4, doors: array<Vector4>) -> array<Vector4> {
    let spots: array<Vector4>;
    let game = body.GetGame();
    let there = body.GetWorldPosition();
    let side = Vector4(-way.Y, way.X, 0.0, 0.0);
    let others = body.GetNPCsAroundObject(far + 4.0);
    let n = 0;
    while n < count {
      let offset = (Cast<Float>(n) - Cast<Float>(count - 1) * 0.5) * 2.0;
      let want = Vector4(there.X + way.X * far + side.X * offset, there.Y + way.Y * far + side.Y * offset, there.Z, 1.0);
      let ground = GameInstance.GetNavigationSystem(game).FindPointInSphereOnlyHumanNavmesh(want, 1.0, NavGenAgentSize.Human, false);
      let walk = Equals(ground.status, worldNavigationRequestStatus.OK) ? TandemDevices.WalkLength(game, ground.point, goal) : -1.0;
      if walk < 0.0 || walk > Vector4.Distance(ground.point, goal) * 1.3 + 1.0 || TandemDevices.Crowded(others, ground.point) || TandemDevices.PassesBy(game, ground.point, goal, doors, 2.5) {
        ArrayClear(spots);
        return spots;
      }
      ArrayPush(spots, ground.point);
      n += 1;
    }
    return spots;
  }

  // A walk from `from` to `to` on the human navmesh that passes within
  // `within` m of one of `marks` on its floor.
  public static func PassesBy(game: GameInstance, from: Vector4, to: Vector4, marks: array<Vector4>, within: Float) -> Bool {
    if ArraySize(marks) == 0 {
      return false;
    }
    let path = GameInstance.GetNavigationSystem(game).CalculatePathOnlyHumanNavmesh(from, to, NavGenAgentSize.Human, 1.0);
    if !IsDefined(path) {
      return false;
    }
    let points = path.path;
    let i = 1;
    while i < ArraySize(points) {
      for mark in marks {
        if TandemDevices.SegmentNear(points[i - 1], points[i], mark, within) {
          return true;
        }
      }
      i += 1;
    }
    return false;
  }

  // The segment from `a` to `b` within `within` m of `p` on the ground
  // plane, `p` on its floor (2 m up or down of an end).
  public static func SegmentNear(a: Vector4, b: Vector4, p: Vector4, within: Float) -> Bool {
    if AbsF(p.Z - a.Z) > 2.0 && AbsF(p.Z - b.Z) > 2.0 {
      return false;
    }
    let dx = b.X - a.X;
    let dy = b.Y - a.Y;
    let length = dx * dx + dy * dy;
    let t = length > 0.0 ? ClampF(((p.X - a.X) * dx + (p.Y - a.Y) * dy) / length, 0.0, 1.0) : 0.0;
    let x = a.X + dx * t - p.X;
    let y = a.Y + dy * t - p.Y;
    return x * x + y * y <= within * within;
  }

  // Someone of `others` within 1.5 m of `at`.
  public static func Crowded(others: array<ref<NPCPuppet>>, at: Vector4) -> Bool {
    for npc in others {
      if IsDefined(npc) && Vector4.Distance(npc.GetWorldPosition(), at) < 1.5 {
        return true;
      }
    }
    return false;
  }

  // The device's willing investigators, as the quickhack wheel's hover lists
  // them: its area effect for the action (AreaEffectVisualizationComponent
  // .StartHighlightingTargets, final.reds (2.50):208106) clears the list
  // (ResetInvestigators) and adds each NPC it reaches within the action's
  // stimulus range (UpdateWillingInvestigators, :497529); ours adds the
  // living NPCs within that range of the device (found around our V, whom
  // the targeting system searches from), without the highlight. That hover
  // sent as an event listed nobody, 4 NPCs 8 m off on both games
  // (2026-12-05; its component may take a first request for one already
  // shown, m_activeEffectIndex, :208025). Returns how many it listed.
  private func ListInvestigators(ps: ref<ScriptableDeviceComponentPS>, body: ref<Device>, range: Float) -> Int32 {
    let player = GetPlayer(this.GetGameInstance());
    if !IsDefined(body) || !IsDefined(player) || range <= 0.0 {
      return 0;
    }
    ps.ClearWillingInvestigators();
    let at = body.GetWorldPosition();
    let npcs = player.GetNPCsAroundObject(Vector4.Distance(player.GetWorldPosition(), at) + range);
    // Ours only, every one of them, as the hover's area effect lists each
    // NPC it reaches (squad mates too: listing only a squad's nearest kept
    // the one whose path failed and dropped the one that walked,
    // pair-device-distract 2026-12-21; research §13.205). A remote V's
    // puppet is no investigator (it was listed, 4 m off,
    // pair-device-distract 2026-12-06); a proxy takes no stimulus of ours
    // (its owner's game lists it).
    let listed = 0;
    for npc in npcs {
      let distance = IsDefined(npc) ? Vector4.Distance(npc.GetWorldPosition(), at) : range + 1.0;
      if distance <= range && this.Investigator(npc) {
        ps.AddWillingInvestigator(npc.GetEntityID());
        listed += 1;
      }
    }
    return listed;
  }

  // A living NPC of ours: no remote V's puppet, no proxy.
  private func Investigator(npc: ref<ScriptedPuppet>) -> Bool {
    return !npc.IsDead() && TandemCombat.PuppetPlayer(this.GetGameInstance(), npc) == 0u && !TandemPresence.IsNpcProxy(npc.GetEntityID());
  }

  // The game's own action of a hack, on a state, for `left` seconds (0: at
  // once), as its device's GetQuickHackActions makes it.
  private static func HackAction(ps: ref<ScriptableDeviceComponentPS>, kind: Int32, record: TweakDBID, program: TweakDBID, left: Float) -> ref<ScriptableDeviceAction> {
    let action: ref<ScriptableDeviceAction>;
    if kind == 0 {
      action = new QuickHackDistraction();
    } else if kind == 1 {
      action = new GlitchScreen();
    } else if kind == 2 {
      action = new OverloadDevice();
    } else if kind == 3 {
      action = new ActivateDevice();
    } else if kind == 4 {
      action = new QuickHackAoeDamage();
    } else if kind == 5 {
      action = new QuickHackHighPitchNoise();
    } else {
      return null;
    }
    action.clearanceLevel = 10;
    action.SetUp(ps);
    if TDBID.IsValid(record) {
      action.SetObjectActionID(record);
    }
    let distract = action as QuickHackDistraction;
    let glitch = action as GlitchScreen;
    let overload = action as OverloadDevice;
    let activate = action as ActivateDevice;
    let blast = action as QuickHackAoeDamage;
    let noise = action as QuickHackHighPitchNoise;
    if IsDefined(distract) {
      distract.SetProperties();
    } else if IsDefined(glitch) {
      glitch.SetProperties(ps.IsGlitching(), record, program);
    } else if IsDefined(overload) {
      overload.SetProperties();
    } else if IsDefined(activate) {
      activate.SetProperties(n"Activate");
    } else if IsDefined(blast) {
      blast.SetProperties();
    } else if IsDefined(noise) {
      noise.SetProperties();
    }
    action.SetDurationValue(left);
    return action;
  }

  // script logic: each event to the one that takes it, no rule
  private func HandleEvents(now: Float) -> Void {
    for event in TandemNative.TakeDeviceEvents() {
      if TandemCarShown.Takes(this.GetGameInstance(), event, this.m_host) {
        // A car's trunk, its lights... (CarShown.reds)
      } else if this.Lifts().Takes(event, this.m_host) {
        // How fast a lift goes, where a quest put it (Lifts.reds)
      } else if TandemStoryEffects.Takes(this.GetGameInstance(), event, this.m_host) {
        // An effect of the host's story (StoryEffects.reds)
      } else if event.kind == 4 {
        // The host's record, again: whatever it names next is the session's.
        for known in this.m_devices {
          if known.known {
            known.known = false;
            known.stale = true;
          }
        }
        this.m_resetAt = now;
      } else if event.kind == 1 && !this.m_host {
        this.OnHostWord(event, now);
      } else if event.kind == 2 && this.m_host {
        this.OnAsked(event);
      } else if event.kind == 3 && this.m_host {
        this.OnRequested(event, now);
      }
    }
  }

  // Guest: the host's word on a device, loaded here or not.
  private func OnHostWord(event: TandemDeviceEvent, now: Float) -> Void {
    let device = this.Track(event.entity, event.cls);
    // A partner's quickhack on it (the bits it turned on since the host's
    // last word, or our last look): its indicator while we are linked
    // (Comms.reds). A record (a join, a resync) is no news.
    if !event.quiet {
      TandemCommsNative.PartnerDevice(event.entity, event.player, device.known ? device.wantFlags : device.flags, event.flags);
    }
    device.known = true;
    device.stale = false;
    device.wantStatus = event.status;
    device.wantFlags = event.flags;
    device.wantValue = event.value;
    device.tries = 0;
    device.hackedBy = event.player;
    // The glitch is over in the session: the hack our copy played is done.
    if !TandemDevices.Has(event.flags, TandemDevices.BitGlitching()) && device.hackUntil > 0.0 && now >= device.hackUntil {
      device.hackUntil = 0.0;
      device.hackBy = 0u;
    }
    let ps = this.StateOf(device);
    if !IsDefined(ps) {
      return; // no state for it here yet: applied when it comes (Look)
    }
    let status = TandemDevices.StatusOf(ps);
    let flags = this.SeenFlagsOf(device, ps, now);
    let value = this.SeenValueOf(device, ps);
    if !device.seen {
      device.seen = true;
      // (our own state: as Look, once the host's word kept it, not again)
      if !device.kept {
        device.ownStatus = status;
        device.ownFlags = TandemDeviceNative.OwnFlags(TandemDevices.Automatic(ps), flags);
        device.ownValue = value;
        this.KeepOwnAttitude(device, ps);
      }
    }
    device.status = status;
    device.flags = flags;
    device.value = value;
    if this.IsWanted(device, status, flags, value) {
      return;
    }
    let how = event.quiet ? "set" : "played";
    this.LogSome(s"devices: \(TandemDevices.Name(device)) by player \(event.player): \(TandemDevices.Describe(event.status, event.flags, event.value)), \(how) (ours: \(TandemDevices.Describe(status, flags, value)))");
    this.Follow(device, ps, now, event.quiet);
  }

  // Host: a guest asks what a device is. Ours says, if we have it.
  private func OnAsked(event: TandemDeviceEvent) -> Void {
    let device = this.Track(event.entity, event.cls);
    let ps = this.StateOf(device);
    if !IsDefined(ps) {
      if !device.attached {
        this.Drop(device);
      }
      return;
    }
    let value = this.SeenValueOf(device, ps);
    device.seen = true;
    device.status = TandemDevices.StatusOf(ps);
    device.flags = TandemDevices.FlagsOf(ps);
    device.value = value;
    TandemNative.ReportDevice(device.entity, device.cls, device.status, device.flags, device.value, 0u);
    if !device.attached {
      this.Drop(device);
    }
  }

  private func Drop(device: ref<TandemDevice>) -> Void {
    this.Unmark(device);
    this.Unindex(device);
    ArrayRemove(this.m_devices, device);
  }

  // Host: a guest operated a device; ours follows, the game's way, and the
  // answer (what it became) goes out a moment later.
  private func OnRequested(event: TandemDeviceEvent, now: Float) -> Void {
    let device = this.Track(event.entity, event.cls);
    let ps = this.StateOf(device);
    if !IsDefined(ps) {
      // Our game has no state for it (never been there): the session takes
      // the guest's word, and ours follows when it comes into our world.
      device.known = true;
      device.wantStatus = event.status;
      device.wantFlags = event.flags;
      device.wantValue = event.value;
      TandemNative.ReportDevice(device.entity, device.cls, event.status, event.flags, event.value, event.player);
      TandemNative.Log(s"devices: \(TandemDevices.Name(device)) by player \(event.player), not in our world yet: taken as said");
      return;
    }
    if !device.seen {
      device.seen = true;
      device.status = TandemDevices.StatusOf(ps);
      device.flags = TandemDevices.FlagsOf(ps);
      device.value = TandemDevices.ValueOf(ps);
    }
    device.by = event.player;
    device.hackedBy = event.player;
    // A guest's quickhack on it: its indicator while we are linked (Comms.reds).
    TandemCommsNative.PartnerDevice(event.entity, event.player, device.flags, event.flags);
    // The game handles the actions on its next frames: answered then. An
    // explosion takes its time to go off (its fuse, its chain).
    // A hack of theirs our copy just took to play (PlayHack) is answered
    // once it runs.
    // Broken only if ours can be: a device our story made indestructible
    // or invulnerable (QuestForceIndestructible, a quest's setting the
    // guest's frozen story never ran) takes no damage here
    // (Device.ProcessDamagePipeline: DESTRUCTIBLE only), so a guest's hit
    // breaks it on its own game alone and our answer puts it back. (An
    // explosion is not only damage: a mine's trigger, a Detonate hack.)
    let flags = TandemDevices.Unharmed(ps, event.flags, TandemDevices.FlagsOf(ps));
    if flags != event.flags {
      TandemNative.Log(s"devices: \(TandemDevices.Name(device)) by player \(event.player): not destructible here (\(EnumValueToString("EDeviceDurabilityType", Cast<Int64>(EnumInt(ps.GetDurabilityType()))))), kept whole");
    }
    let blast = TandemDevices.Has(flags, TandemDevices.BitExploded()) && !TandemDevices.Has(device.flags, TandemDevices.BitExploded());
    device.answerAt = MaxF(device.answerAt, now + (blast ? 1.5 : 0.25));
    device.settleUntil = MaxF(device.settleUntil, device.answerAt);
    this.Apply(device, ps, event.status, flags, event.value, false, event.player);
  }

  // A word's breakage taken only by a device that can be damaged here:
  // for one that is not DESTRUCTIBLE, broken as ours is.
  private static func Unharmed(ps: ref<ScriptableDeviceComponentPS>, flags: Int32, has: Int32) -> Int32 {
    if Equals(ps.GetDurabilityType(), EDeviceDurabilityType.DESTRUCTIBLE) {
      return flags;
    }
    let broken = TandemDevices.BitBroken();
    return flags - (flags & broken) + (has & broken);
  }

  // ---- making a device something, the game's way ----

  private func Quest(ps: ref<ScriptableDeviceComponentPS>, action: CName) -> Bool {
    let quest = ps.GetQuestActionByName(action) as ScriptableDeviceAction;
    if !IsDefined(quest) {
      return false;
    }
    GameInstance.GetPersistencySystem(this.GetGameInstance()).QueuePSDeviceEvent(quest);
    return true;
  }

  private func Send(ps: ref<ScriptableDeviceComponentPS>, evt: ref<Event>) -> Void {
    GameInstance.GetPersistencySystem(this.GetGameInstance()).QueuePSEvent(ps.GetID(), ps.GetClassName(), evt);
  }

  // quiet: a record to set (a join, a resync, our own save put back), not
  // a change to play. by: (host) the guest whose doing it is, else 0.
  private func Apply(device: ref<TandemDevice>, ps: ref<ScriptableDeviceComponentPS>, status: Int32, flags: Int32, value: Int32, quiet: Bool, by: Uint32) -> Void {
    let game = this.GetGameInstance();
    let loaded = IsDefined(GameInstance.FindEntityByID(game, device.entity));
    let has = TandemDevices.FlagsOf(ps);
    let was = TandemDevices.StatusOf(ps);
    if was != status {
      if status == -2 {
        this.Quest(ps, n"ForceDisabled");
      } else if status == -1 {
        this.Quest(ps, n"ForceUnpower");
      } else {
        if was == -2 {
          this.Quest(ps, n"ForceEnabled");
        } else if was == -1 {
          this.Quest(ps, n"ForcePower");
        }
        this.Quest(ps, status == 1 ? n"ForceON" : n"ForceOFF");
      }
    }
    let durability = TandemDevices.BitIndestructible() + TandemDevices.BitInvulnerable();
    if (flags & durability) != (has & durability) {
      // A quest's QuestForce* on the host (or our own save's type put back),
      // as its handler sets it: in place, no notifier (no quest of ours ran).
      if TandemDevices.Has(flags, TandemDevices.BitInvulnerable()) {
        ps.SetDurabilityType(EDeviceDurabilityType.INVULNERABLE);
      } else if TandemDevices.Has(flags, TandemDevices.BitIndestructible()) {
        ps.SetDurabilityType(EDeviceDurabilityType.INDESTRUCTIBLE);
      } else {
        ps.SetDurabilityType(EDeviceDurabilityType.DESTRUCTIBLE);
      }
    }
    if TandemDevices.Differ(flags, has, TandemDevices.BitBroken()) {
      // Broken by a hit somewhere else: no action does that, the state
      // says so (its look follows when it next resolves its state).
      ps.SetDurabilityState(TandemDevices.Has(flags, TandemDevices.BitBroken()) ? EDeviceDurabilityState.BROKEN : EDeviceDurabilityState.NOMINAL);
    }
    let door = ps as DoorControllerPS;
    if IsDefined(door) {
      this.ApplyDoor(door, has, flags);
    }
    let lift = ps as LiftControllerPS;
    if IsDefined(lift) {
      // A record is put there (the cabin teleports); a word our copy has
      // still to follow (tried again: its own ride was on when the word
      // came) rides there, as a live one: a cabin that teleports leaves the
      // V standing in it behind.
      this.ApplyLift(lift, value, loaded && (!quiet || device.tries > 0));
      // Held on its way by the host's quest, or let go: ours too, as a quest
      // does (its cabin stops where it is: the two left together).
      let pause = TandemDeviceNative.LiftPause(EnumInt(lift.GetMovementState()), TandemDevices.Has(flags, TandemDevices.BitPaused()));
      if pause != 0 {
        this.Quest(lift, pause > 0 ? n"QuestStopElevator" : n"QuestResumeElevator");
      }
    }
    let disposal = ps as DisposalDeviceControllerPS;
    if IsDefined(disposal) && value >= 0 && disposal.GetNumberOfUses() != value {
      // A body put in it elsewhere (or our own save's count back): its uses,
      // and its look (the light, the frost of a full one).
      let fewer = value < disposal.GetNumberOfUses();
      disposal.TandemSetUses(value);
      let container = loaded ? GameInstance.FindEntityByID(game, device.entity) as DisposalDevice : null;
      if IsDefined(container) {
        container.TandemShowUses(fewer && !quiet);
      }
    }
    let explosive = ps as ExplosiveDeviceControllerPS;
    if IsDefined(explosive) && TandemDevices.Differ(flags, has, TandemDevices.BitExploded()) {
      if !TandemDevices.Has(flags, TandemDevices.BitExploded()) {
        // Whole again only as a record (our own save put back): what went
        // up in front of us stays up, whatever anyone says meanwhile.
        if quiet {
          explosive.SetExplodedState(false);
          // In front of us: its wreck put back whole in place (the parts its
          // explosion toggled, its look, its role, its health), not only once
          // it streams in again (devices.md, "A wreck put back whole").
          let whole = loaded ? GameInstance.FindEntityByID(game, device.entity) as ExplosiveDevice : null;
          if IsDefined(whole) && !whole.TandemShowWhole() {
            TandemDegraded.Fallback("device not matched", s"\(TandemDevices.Name(device)) stays a wreck here until it streams in again: its own save has it whole");
          }
        }
      } else if loaded && !quiet {
        // Played here, as a quest would: the blast, its sound, its damage
        // (to our own V; to NPCs when ours is the host's game). A guest's
        // doing goes off from its puppet: its kills and its crime are that
        // V's (Npcs.reds KillerOf, Police.reds), as when a V sets one off.
        let puppet = by != 0u ? TandemNpcs.PuppetOf(game, by) : null;
        let barrel = GameInstance.FindEntityByID(game, device.entity) as ExplosiveDevice;
        if IsDefined(puppet) && IsDefined(barrel) {
          barrel.TandemDetonate(puppet);
          TandemNative.Log(s"devices: \(TandemDevices.Name(device)) set off by player \(by)'s puppet");
        } else {
          this.Quest(ps, n"ForceDetonate");
        }
      } else {
        explosive.SetExplodedState(true);
        // A record (a join, a resync) for one standing whole in front of
        // us: the wreck the engine gives one that streams in exploded
        // (ExplosiveDevice.ResolveGameplayState), with no blast: a record
        // hurts nobody. Not loaded: that look comes when it streams in.
        let wreck = loaded ? GameInstance.FindEntityByID(game, device.entity) as ExplosiveDevice : null;
        if IsDefined(wreck) && explosive.DoExplosiveResolveGameplayLogic() {
          if wreck.TandemShowExploded() {
            TandemNative.Log(s"devices: \(TandemDevices.Name(device)) set as the host's wreck, in front of us");
          } else {
            TandemDegraded.Fallback("device not matched", s"\(TandemDevices.Name(device)) stays whole here: the host's is exploded");
          }
        }
      }
    }
    // A camera or turret turned: friendly to every V here, the way the
    // Friendly Mode quickhack makes it (SetDeviceAttitude), or back. Not
    // streamed in: its state says so, and its entity is turned when it
    // comes (KeepFriendly). Not while our V holds it (the takeover's own).
    let sensor = ps as SensorDeviceControllerPS;
    if IsDefined(sensor) && !sensor.IsControlledByPlayer() && TandemDevices.Differ(flags, has, TandemDevices.BitFriendly()) {
      if TandemDevices.Has(flags, TandemDevices.BitFriendly()) {
        // A player's turn, in another game: no quest's force here any more.
        TandemDevices.PlayerTurned(sensor);
        sensor.SetIsAttitudeChanged(true);
        if loaded {
          this.KeepFriendly(device, ps, true);
        }
      } else {
        sensor.SetIsAttitudeChanged(false);
        if loaded {
          this.Unbefriend(device);
        }
      }
    }
    let point = ps as AccessPointControllerPS;
    if IsDefined(point) && TandemDevices.Differ(flags, has, TandemDevices.BitBreached()) {
      if TandemDevices.Has(flags, TandemDevices.BitBreached()) {
        // Breached once, for everyone (Breach.reds): the network opens up,
        // and the game offers no jack-in into it again; what the breach
        // paid went to who did it, and its daemons run where their
        // targets are owned.
        this.Send(ps, new BreachAccessPointEvent());
        ps.TandemSetMinigameWon(true);
      } else if quiet {
        this.Quest(ps, n"ResetNetworkBreachState"); // our own save: not breached
        ps.TandemSetMinigameWon(false);
      }
    }
    // An access point is open when breached (SetIsBreached): never through
    // SetExposeQuickHacks, whose handler there runs RefreshSlaves, the
    // daemons of whatever our minigame blackboard last had and its rewards.
    if !IsDefined(point) && TandemDevices.Differ(flags, has, TandemDevices.BitExposed()) {
      if TandemDevices.Has(flags, TandemDevices.BitExposed()) {
        let expose = new SetExposeQuickHacks();
        expose.clearanceLevel = 2;
        expose.SetUp(ps);
        expose.SetProperties();
        ps.ExecutePSAction(expose, ps);
      } else if quiet {
        this.Send(ps, new RevokeQuickHackAccess());
      }
    }
    if TandemDevices.Differ(flags, has, TandemDevices.BitHacked()) {
      // In place, as SetQuickHackEvent's handler sets it: queued, the look
      // of the same tick read it unchanged and told the session so (a
      // camera turned hostile again stayed "off, hacked", marked,
      // pair-devices-camera 2026-12-01).
      ps.TandemSetQuickHacked(TandemDevices.Has(flags, TandemDevices.BitHacked()));
    }
    if TandemDevices.Differ(flags, has, TandemDevices.BitGlitching()) {
      // Its look; a player's quickhack is played whole (its length, its
      // stimulus, its hacker) by its DeviceHack (PlayHack). A lure of
      // another player's that our copy plays (taken before the word, Tick)
      // glitches it itself, once, as in vanilla: no quest glitch before it.
      let other = this.ReplayBy(device, this.m_now) != 0u;
      let left = other ? device.hackUntil - this.m_now : 0.0;
      if !TandemDevices.Has(flags, TandemDevices.BitGlitching()) {
        this.Quest(ps, n"QuestStopGlitch");
      } else if TandemDeviceNative.GlitchIsTheHacks(device.hackKind, left) {
        TandemNative.LogDebug(s"devices: \(TandemDevices.Name(device)) glitches by player \(device.hackBy)'s \(TandemDevices.HackName(device.hackKind)) it plays, not the word's");
      } else {
        this.Quest(ps, n"QuestStartGlitch");
      }
    }
    let media = ps as MediaDeviceControllerPS;
    if IsDefined(media) && value >= 0 && media.GetActiveStationIndex() != value {
      let channel = new QuestSetChannel();
      channel.clearanceLevel = 99;
      channel.SetUp(ps);
      channel.SetProperties(value);
      GameInstance.GetPersistencySystem(game).QueuePSDeviceEvent(channel);
    }
    let security = ps as SecuritySystemControllerPS;
    if IsDefined(security) && value >= 1 && value <= 3 && EnumInt(security.GetSecurityState()) != value {
      this.ApplySecurity(security, value, by);
    }
  }

  // ForceOpen unlocks and unseals, ForceLock and ForceClose unseal,
  // ForceSeal closes: in the order that leaves the door as asked.
  private func ApplyDoor(door: ref<DoorControllerPS>, has: Int32, flags: Int32) -> Void {
    let open = TandemDevices.Has(flags, TandemDevices.BitOpen());
    let locked = TandemDevices.Has(flags, TandemDevices.BitLocked());
    let sealed = TandemDevices.Has(flags, TandemDevices.BitSealed());
    if open {
      if !TandemDevices.Has(has, TandemDevices.BitOpen()) {
        this.Quest(door, n"ForceOpen");
      }
      return;
    }
    if TandemDevices.Has(has, TandemDevices.BitOpen()) {
      this.Quest(door, n"ForceClose");
    }
    if TandemDevices.Differ(flags, has, TandemDevices.BitLocked()) {
      this.Quest(door, locked ? n"ForceLock" : n"ForceUnlock");
    }
    if sealed {
      if !TandemDevices.Has(has, TandemDevices.BitSealed()) {
        this.Quest(door, n"ForceSeal");
      }
    } else if TandemDevices.Has(has, TandemDevices.BitSealed()) && !locked {
      this.Quest(door, n"ForceUnseal");
    }
  }

  // A lift someone rides leaves in every game at once (GoToFloor: its own
  // doors, its own ride); set quietly, or streamed out, it is just there.
  private func ApplyLift(lift: ref<LiftControllerPS>, floor: Int32, ride: Bool) -> Void {
    if floor < 0 {
      return;
    }
    // On its way somewhere: looked at again when it arrives. Asked first:
    // its active floor is still the one it left (ChangeActiveFloor on
    // arrival), a ride back there read as "at floor 1 already" while the
    // cabin was still going down (pair-devices-lift, 2026-12-05). Paused
    // on its way (a quest holds it) is on its way: the game's QuestGoToFloor
    // would start a ride on a lift the quest stopped.
    if TandemDeviceNative.LiftRides(EnumInt(lift.GetMovementState())) {
      if ride {
        TandemNative.Log(s"devices: lift \(TandemNative.EntityHex(PersistentID.ExtractEntityID(lift.GetID()))) is moving: floor \(floor) not asked now");
      }
      return;
    }
    if lift.GetActiveFloor() == floor {
      if ride {
        TandemNative.Log(s"devices: lift \(TandemNative.EntityHex(PersistentID.ExtractEntityID(lift.GetID()))) is at floor \(floor) already");
      }
      return;
    }
    let game = this.GetGameInstance();
    if this.Lifts().JustPut(PersistentID.ExtractEntityID(lift.GetID()), floor) {
      return;
    }
    if ride {
      let go = new QuestGoToFloor();
      go.clearanceLevel = 99;
      go.tandemWaits = TandemLifts.NeverWaits();
      go.SetUp(lift);
      go.SetProperties(floor);
      GameInstance.GetPersistencySystem(game).QueuePSDeviceEvent(go);
    } else {
      let put = new QuestForceTeleportToFloor();
      put.clearanceLevel = 99;
      put.SetUp(lift);
      put.SetProperties(floor);
      GameInstance.GetPersistencySystem(game).QueuePSDeviceEvent(put);
    }
  }

  // The alarm. Host, a guest's doing (its copy of a camera saw its V): our
  // system hears of that V where its puppet stands, so our NPCs go there.
  // Anyone else: the system is put in the state the host has.
  private func ApplySecurity(security: ref<SecuritySystemControllerPS>, state: Int32, by: Uint32) -> Void {
    let game = this.GetGameInstance();
    if by != 0u && state >= 2 {
      let system = GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemSystem") as TandemSystem;
      let puppet: ref<GameObject>;
      if IsDefined(system) {
        puppet = system.PuppetOf(by);
      }
      if IsDefined(puppet) {
        let kind = state == 3 ? ESecurityNotificationType.COMBAT : ESecurityNotificationType.ALARM;
        security.ReportPotentialSituation(security.ActionSecurityBreachNotification(puppet.GetWorldPosition(), puppet, kind));
        return;
      }
    }
    let set = new SetSecuritySystemState();
    set.state = IntEnum<ESecuritySystemState>(state);
    this.Send(security, set);
  }

  // ---- a camera or turret turned: friendly to every V ----

  // Our V or a partner's puppet (from any thread: it only reads).
  public static func IsAnyV(game: GameInstance, target: wref<GameObject>) -> Bool {
    if !IsDefined(target) {
      return false;
    }
    if target.IsPlayer() {
      return true;
    }
    let system = TandemSystem.Of(game);
    return IsDefined(system) && system.PlayerOfPuppet(target.GetEntityID()) != 0u;
  }

  // The remote players' bodies here.
  private func Puppets() -> array<ref<GameObject>> {
    let bodies: array<ref<GameObject>>;
    let system = TandemSystem.Of(this.GetGameInstance());
    if IsDefined(system) {
      for player in system.PuppetPlayers() {
        let body = system.PuppetOf(player);
        if IsDefined(body) {
          ArrayPush(bodies, body);
        }
      }
    }
    return bodies;
  }

  // Whoever turned it (any player, in any game: the session's word is its
  // state's), a camera or turret in our world is friendly to our V the way
  // the Friendly Mode quickhack makes it (the game's own SetDeviceAttitude,
  // once its entity is here: its state alone left it hostile to our V, which
  // its alarm then called an intruder), and to every puppet as it is to our
  // V. Each look, so a puppet that comes later, and an entity that streams in
  // again, are turned too. fresh: the word just came (Apply): our V too
  // when it is not friendly yet; else only when it is hostile (a Friendly
  // Mode that ran out leaves it neutral, as in solo). On the tick (Look,
  // Apply): no hook does this.
  private func KeepFriendly(device: ref<TandemDevice>, ps: ref<ScriptableDeviceComponentPS>, fresh: Bool) -> Void {
    let sensor = ps as SensorDeviceControllerPS;
    if !IsDefined(sensor) || sensor.IsControlledByPlayer() {
      return;
    }
    let body = GameInstance.FindEntityByID(this.GetGameInstance(), device.entity) as SensorDevice;
    if !IsDefined(body) {
      return;
    }
    if !TandemDevices.Turned(sensor) {
      if device.befriended {
        this.Unbefriend(device);
      }
      return;
    }
    let did = body.TandemKeepFriendly(this.Puppets(), fresh);
    if did > 0 {
      let line = s"devices: \(TandemDevices.Name(device)) turned for every V here: \(did == 1 || did == 3 ? "our V (the game's own SetDeviceAttitude)" : "our V already") and \(did >= 2 ? "the puppets" : "no puppet to turn")";
      // Once a turn in the log; again (an action the game did not take yet,
      // a puppet that came) in the debug log.
      if fresh || !device.befriended {
        TandemNative.Log(line);
      } else {
        TandemNative.LogDebug(line);
      }
      device.befriended = true;
    }
  }

  // The session's word cleared it: hostile again as its own was, for our V
  // and every puppet.
  private func Unbefriend(device: ref<TandemDevice>) -> Void {
    device.befriended = false;
    let body = GameInstance.FindEntityByID(this.GetGameInstance(), device.entity) as SensorDevice;
    if IsDefined(body) && !body.GetDevicePS().IsControlledByPlayer() {
      body.TandemUnbefriend(this.Puppets());
      TandemNative.Log(s"devices: \(TandemDevices.Name(device)) back to its own attitude for every V here");
    }
  }

  // ---- a partner's hack of an enemy's device, marked ----

  // An enemy's: on a security system that is not our V's friend, or a camera
  // or turret whose own side (before it was turned) is hostile to our V. A
  // device of ours or a neutral one shows nothing.
  private func WasEnemy(ps: ref<ScriptableDeviceComponentPS>, body: ref<GameObject>) -> Bool {
    let player = GetPlayer(this.GetGameInstance());
    if !IsDefined(player) || !IsDefined(player.GetAttitudeAgent()) {
      return false;
    }
    let ours = player.GetAttitudeAgent().GetAttitudeGroup();
    let security = ps.GetSecuritySystem();
    if IsDefined(security) && NotEquals(GameInstance.GetAttitudeSystem(this.GetGameInstance()).GetAttitudeRelation(security.GetSecuritySystemAttitudeGroupName(), ours), EAIAttitude.AIA_Friendly) {
      return true;
    }
    let sensor = body as SensorDevice;
    return IsDefined(sensor) && sensor.TandemOwnSideHostile(ours);
  }

  // Twice a second: a marker (world, minimap, map; the hacker's colour,
  // "Hacked by NAME") on each enemy's device in our world another player's
  // hack holds; gone when that ends, the device leaves our world, or the
  // markers are switched off.
  private func UpdateMarks() -> Void {
    let game = this.GetGameInstance();
    let shown = TandemSettings.Markers();
    for device in this.m_devices {
      if device.hackedBy != 0u || device.mark.value != 0ul {
        let want = false;
        let body: ref<GameObject>;
        let ps: ref<ScriptableDeviceComponentPS>;
        if shown && device.attached && device.hackedBy != 0u && device.hackedBy != this.m_you {
          body = GameInstance.FindEntityByID(game, device.entity) as GameObject;
          ps = this.StateOf(device);
          // Distracted (any device), turned or shut down (an enemy's): core
          // devices::Marked.
          // Glitching after a trap of theirs went off is what it left, not a lure.
          let theirs = device.hackBy == device.hackedBy;
          let playing = theirs && this.Now() < device.markUntil;
          want = IsDefined(body) && IsDefined(ps) && TandemDeviceNative.Marked(TandemDevices.StatusOf(ps), TandemDevices.FlagsOf(ps), this.WasEnemy(ps, body), playing, theirs ? device.hackKind : -1);
        }
        if !want {
          this.Unmark(device);
        } else if device.mark.value == 0ul || device.markBy != device.hackedBy {
          this.Unmark(device);
          let comms = TandemComms.Of(game);
          if IsDefined(comms) {
            let name = TandemCoop.NameOf(device.hackedBy);
            device.mark = comms.MarkerOn(body, n"Use", TandemText.F("Devices-HackedBy", name), TandemText.F("Devices-HackedByDescription", name), device.hackedBy);
            device.markBy = device.hackedBy;
            TandemNative.Log(s"devices: \(TandemDevices.Name(device)) marked: hacked by player \(device.hackedBy), registered \(device.mark.value != 0ul)");
          }
        }
      }
    }
  }

  private func Unmark(device: ref<TandemDevice>) -> Void {
    if device.mark.value == 0ul {
      return;
    }
    GameInstance.GetMappinSystem(this.GetGameInstance()).UnregisterMappin(device.mark);
    TandemNative.Log(s"devices: \(TandemDevices.Name(device)) unmarked (player \(device.markBy)'s hack)");
    let none: NewMappinID;
    device.mark = none;
    device.markBy = 0u;
  }

  // (test) TestQuery.reds, "device KIND WHAT": the nearest device of a kind
  // within 40 m, read from the game. attitude: its attitude to our V;
  // puppet: to the first puppet; target: what it follows (none, V, puppet,
  // other); alarm: its security system's state (none: on none); ride: a
  // lift's floor, or where it is going; mark: the
  // player whose hack is marked on it (0: none); look: an explosive's
  // entity, whole or wreck (none: not one, or not in our world). KIND may
  // be a device's entity (hex, as the commands name it) instead.
  public func Query(kind: String, what: String) -> String {
    let distance = 40.0;
    let device = this.ByHex(kind);
    if !IsDefined(device) {
      device = this.Nearest(kind, distance);
    }
    if !IsDefined(device) {
      return "none";
    }
    let game = this.GetGameInstance();
    let body = GameInstance.FindEntityByID(game, device.entity) as GameObject;
    let ps = this.StateOf(device);
    let player = GetPlayer(game);
    let puppets = this.Puppets();
    if Equals(what, "attitude") {
      return IsDefined(body) && IsDefined(player) ? TandemDevices.AttitudeWord(GameObject.GetAttitudeTowards(body, player)) : "none";
    }
    if Equals(what, "puppet") {
      return IsDefined(body) && ArraySize(puppets) > 0 ? TandemDevices.AttitudeWord(GameObject.GetAttitudeTowards(body, puppets[0])) : "none";
    }
    if Equals(what, "target") {
      let sensor = body as SensorDevice;
      let target: wref<GameObject> = null;
      if IsDefined(sensor) {
        target = sensor.GetCurrentlyFollowedTarget();
      }
      if !IsDefined(target) {
        return "none";
      }
      if target == player {
        return "V";
      }
      for puppet in puppets {
        if target == puppet {
          return "puppet";
        }
      }
      return "other";
    }
    if Equals(what, "alarm") {
      let security = IsDefined(ps) ? ps.GetSecuritySystem() : null;
      return IsDefined(security) ? EnumValueToString("ESecuritySystemState", Cast<Int64>(EnumInt(security.GetSecurityState()))) : "none";
    }
    if Equals(what, "mark") {
      return IntToString(Cast<Int32>(device.markBy));
    }
    // Where it stands, "X Y Z" (a scenario measures NPCs walking over).
    if Equals(what, "where") {
      if !IsDefined(body) {
        return "none";
      }
      let at = body.GetWorldPosition();
      return s"\(FloatToStringPrec(at.X, 2)) \(FloatToStringPrec(at.Y, 2)) \(FloatToStringPrec(at.Z, 2))";
    }
    // A lift's ride: "at floor N", "moving to N", or "paused on its way to
    // N" (a quest's hold) (none: not a lift).
    if Equals(what, "ride") {
      let lift = ps as LiftControllerPS;
      if !IsDefined(lift) {
        return "none";
      }
      if !lift.IsMoving() && TandemDeviceNative.LiftRides(EnumInt(lift.GetMovementState())) {
        return s"paused on its way to \(lift.GetTargetFloor())";
      }
      return lift.IsMoving() ? s"moving to \(lift.GetTargetFloor())" : s"at floor \(lift.GetActiveFloor())";
    }
    // The hack our copy plays: "player P, S s left" (none: none).
    if Equals(what, "hack") {
      let now = this.Now();
      return device.hackUntil > now ? s"player \(device.hackBy), \(FloatToStringPrec(device.hackUntil - now, 1)) s left" : "none";
    }
    // Its persistent state as the game has it now: "off, broken, value 0".
    if Equals(what, "state") {
      return IsDefined(ps) ? TandemDevices.Describe(TandemDevices.StatusOf(ps), TandemDevices.FlagsOf(ps), TandemDevices.ValueOf(ps)) : "none";
    }
    // Where an investigator of its distraction goes: "W workspot(s), N
    // point(s)": its DeviceInvestigation workspots and its investigation
    // points (Device.GetNodePosition, the stimulus's investigationSpots)
    // (research §13.205; none: not a device).
    if Equals(what, "spots") {
      let machine = body as Device;
      if !IsDefined(machine) {
        return "none";
      }
      let points = machine.GetNodePosition();
      return s"\(machine.GetNumberOfWorkpotsForAIAction(gamedataWorkspotActionType.DeviceInvestigation)) workspot(s), \(ArraySize(points)) point(s)";
    }
    if Equals(what, "look") {
      let explosive = body as ExplosiveDevice;
      return IsDefined(explosive) ? explosive.TandemLook() : "none";
    }
    return "unknown";
  }

  // The followed device of that entity (hex, TandemNative.EntityHex).
  private func ByHex(hex: String) -> ref<TandemDevice> {
    for device in this.m_devices {
      if Equals(TandemNative.EntityHex(device.entity), hex) {
        return device;
      }
    }
    return null;
  }

  private static func AttitudeWord(attitude: EAIAttitude) -> String {
    switch attitude {
      case EAIAttitude.AIA_Friendly:
        return "friendly";
      case EAIAttitude.AIA_Neutral:
        return "neutral";
      default:
        return "hostile";
    }
  }

  // ---- hits ----

  // A hit dealt by a device (a turret, a mine, a barrel going up), whoever
  // set it off.
  public static func IsDeviceHit(hitEvent: ref<gameHitEvent>) -> Bool {
    if !IsDefined(hitEvent) || !IsDefined(hitEvent.attackData) {
      return false;
    }
    return IsDefined(hitEvent.attackData.GetSource() as Device) || IsDefined(hitEvent.attackData.GetInstigator() as Device);
  }

  // ---- commands (tools/game.sh cmd device ...) ----

  private static func IsKind(ps: ref<ScriptableDeviceComponentPS>, kind: String) -> Bool {
    if Equals(kind, "") || Equals(kind, "any") {
      return true;
    }
    if Equals(kind, "door") {
      return IsDefined(ps as DoorControllerPS);
    }
    // A door that opens itself for who comes near (EDoorType.AUTOMATIC),
    // neither locked nor sealed: a locked one opens for nobody
    // (pair-devices-autodoor took one, 2026-11-28); nor a lift's, which its
    // cabin opens (a lift prefab's door stayed shut, 2026-12-01).
    if Equals(kind, "autodoor") {
      let door = ps as DoorControllerPS;
      return IsDefined(door) && Equals(door.GetDoorType(), EDoorType.AUTOMATIC) && !door.IsLocked() && !door.IsSealed() && !door.IsLiftDoor();
    }
    // A placed trap that goes off when a V walks into it, still whole.
    if Equals(kind, "mine") {
      let trap = ps as ExplosiveTriggerDeviceControllerPS;
      return IsDefined(trap) && !trap.IsExploded();
    }
    if Equals(kind, "lift") {
      return IsDefined(ps as LiftControllerPS);
    }
    if Equals(kind, "camera") {
      return IsDefined(ps as SurveillanceCameraControllerPS);
    }
    if Equals(kind, "turret") {
      return IsDefined(ps as SecurityTurretControllerPS);
    }
    // A sniper nest (Phantom Liberty, Dogtown): held as a turret is.
    if Equals(kind, "nest") {
      return IsDefined(ps as SniperNestControllerPS);
    }
    // A turret the session follows (Turrets.reds): not the police's, which
    // stand at street corners (every fixture's nearest was one, 2026-11-21).
    if Equals(kind, "sentry") {
      let turret = ps as SecurityTurretControllerPS;
      return IsDefined(turret) && !turret.IsPartOfPrevention();
    }
    // One still whole: a barrel that went up (an earlier test, a fight)
    // stays exploded for the rest of the game.
    if Equals(kind, "barrel") {
      let explosive = ps as ExplosiveDeviceControllerPS;
      return IsDefined(explosive) && !IsDefined(ps as SensorDeviceControllerPS) && !explosive.IsExploded();
    }
    if Equals(kind, "ap") {
      return IsDefined(ps as AccessPointControllerPS);
    }
    // A container for bodies that still takes one.
    if Equals(kind, "disposal") {
      let container = ps as DisposalDeviceControllerPS;
      return IsDefined(container) && container.GetNumberOfUses() > 0;
    }
    if Equals(kind, "radio") {
      return IsDefined(ps as MediaDeviceControllerPS);
    }
    // A vending machine (drinks, food, ice, weapons) and a billboard (an
    // ad screen): devices like any other, on, off, broken (devices.md).
    // ATMs have no controller class of their own in 2.50's scripts.
    if Equals(kind, "vending") {
      return IsDefined(ps as VendingMachineControllerPS);
    }
    if Equals(kind, "billboard") {
      return IsDefined(ps as BillboardDeviceControllerPS);
    }
    // What a quickhack distracts, glitches, overloads or sets off
    // (devices.md, "A device's quickhack, on every copy").
    if Equals(kind, "tv") {
      return IsDefined(ps as TVControllerPS);
    }
    if Equals(kind, "speaker") {
      return IsDefined(ps as SpeakerControllerPS);
    }
    if Equals(kind, "jukebox") {
      return IsDefined(ps as JukeboxControllerPS);
    }
    if Equals(kind, "arcade") {
      return IsDefined(ps as ArcadeMachineControllerPS);
    }
    if Equals(kind, "light") {
      return IsDefined(ps as GameplayLightControllerPS);
    }
    // A fuse box (it powers what it is connected to) or a generator (its
    // overload, a short circuit with its EMP, is its quickhack).
    let fuse = ps as FuseBoxControllerPS;
    if Equals(kind, "fusebox") {
      return IsDefined(fuse) && !fuse.IsGenerator() && !fuse.IsOverloaded();
    }
    if Equals(kind, "generator") {
      return IsDefined(fuse) && fuse.IsGenerator() && !fuse.IsOverloaded();
    }
    // A trap set off by its activation (steam, an industrial arm).
    if Equals(kind, "activated") {
      return IsDefined(ps as ActivatedDeviceControllerPS);
    }
    // A club's or a venue's security locker (VRecord.reds, "security
    // lockers").
    if Equals(kind, "locker") {
      return IsDefined(ps as SecurityLockerControllerPS);
    }
    return false;
  }

  // The entity of the nearest device of a kind, within `distance` (Breach.reds,
  // Interact.reds).
  // A spawned sensor device of ours within `within` metres of `at` (none:
  // none here): the one another player holds by its place.
  public func SpawnedSensorNear(at: Vector4, within: Float) -> ref<SensorDevice> {
    let best: ref<SensorDevice>;
    let bestFar = within;
    for id in this.m_spawnedSensors {
      let sensor = GameInstance.FindEntityByID(this.GetGameInstance(), id) as SensorDevice;
      if IsDefined(sensor) {
        let where = sensor.GetWorldPosition();
        let far = Vector4.Distance(at, where);
        if far <= bestFar {
          best = sensor;
          bestFar = far;
        }
      }
    }
    return best;
  }

  public func NearestOf(kind: String, distance: Float) -> ref<GameObject> {
    let device = this.Nearest(kind, distance);
    return IsDefined(device) ? GameInstance.FindEntityByID(this.GetGameInstance(), device.entity) as GameObject : null;
  }

  // The nearest device of a kind in our world, within `distance` of our V.
  private func Nearest(kind: String, out distance: Float) -> ref<TandemDevice> {
    let game = this.GetGameInstance();
    let player = GetPlayer(game);
    let best: ref<TandemDevice>;
    if !IsDefined(player) {
      return null;
    }
    let here = player.GetWorldPosition();
    for device in this.m_devices {
      if device.attached {
        let object = GameInstance.FindEntityByID(game, device.entity) as GameObject;
        let ps = this.StateOf(device);
        if IsDefined(object) && IsDefined(ps) && (TandemDevices.IsKind(ps, kind) || Equals(TandemNative.EntityHex(device.entity), kind)) {
          let far = Vector4.Distance(here, object.GetWorldPosition());
          if far < distance {
            distance = far;
            best = device;
          }
        }
      }
    }
    return best;
  }

  // (test, Fixtures.reds: fixture check) The devices of our world within
  // `radius` m of our V by class, then the nearest of each kind the device
  // commands take, within 200 m, with where it stands: a scenario's spot
  // confirmed, or the way to a better one.
  public func Survey(radius: Float) -> Void {
    let game = this.GetGameInstance();
    let player = GetPlayer(game);
    if !IsDefined(player) {
      return;
    }
    let here = player.GetWorldPosition();
    let classes: array<CName>;
    let counts: array<Int32>;
    let total = 0;
    for device in this.m_devices {
      let object: ref<GameObject>;
      if device.attached {
        object = GameInstance.FindEntityByID(game, device.entity) as GameObject;
      }
      if IsDefined(object) && Vector4.Distance(here, object.GetWorldPosition()) <= radius {
        total += 1;
        let found = -1;
        let i = 0;
        while i < ArraySize(classes) {
          if Equals(classes[i], device.cls) {
            found = i;
          }
          i += 1;
        }
        if found < 0 {
          ArrayPush(classes, device.cls);
          ArrayPush(counts, 1);
        } else {
          counts[found] += 1;
        }
      }
    }
    let listed = "";
    let j = 0;
    while j < ArraySize(classes) {
      let separator = j > 0 ? ", " : "";
      listed += s"\(separator)\(NameToString(classes[j])) \(counts[j])";
      j += 1;
    }
    TandemNative.Log(s"fixture: devices within \(radius) m: \(total) (\(listed))");
    let kinds: array<String> = ["door", "autodoor", "lift", "camera", "turret", "sentry", "nest", "barrel", "mine", "ap", "radio", "vending", "billboard", "tv", "speaker", "jukebox", "arcade", "light", "fusebox", "generator", "activated", "locker"];
    for kind in kinds {
      let distance = 200.0;
      let device = this.Nearest(kind, distance);
      let object: ref<GameObject>;
      let ps: ref<ScriptableDeviceComponentPS>;
      if IsDefined(device) {
        object = GameInstance.FindEntityByID(game, device.entity) as GameObject;
        ps = this.StateOf(device);
      }
      if IsDefined(object) && IsDefined(ps) {
        let at = object.GetWorldPosition();
        TandemNative.Log(s"fixture: nearest \(kind) \(TandemDevices.Name(device)) at \(distance) m (\(at.X) \(at.Y) \(at.Z)): \(TandemDevices.Describe(TandemDevices.StatusOf(ps), TandemDevices.FlagsOf(ps), TandemDevices.ValueOf(ps)))");
      } else {
        TandemNative.Log(s"fixture: no \(kind) within 200 m");
      }
    }
  }

  // (test, Parity.reds) every device we follow within `radius` of one of
  // `centers` (the Vs drawn here), with its state as the session says it:
  // one "parity device:" line each. How many.
  public func ParityList(centers: array<ref<GameObject>>, radius: Float) -> Int32 {
    let game = this.GetGameInstance();
    let count = 0;
    for device in this.m_devices {
      let object: ref<GameObject>;
      if device.attached {
        object = GameInstance.FindEntityByID(game, device.entity) as GameObject;
      }
      let ps = IsDefined(object) ? this.StateOf(device) : null;
      if IsDefined(ps) && TandemParity.Within(object, centers, radius) {
        let at = object.GetWorldPosition();
        TandemNative.Log(s"parity device: \(TandemNative.EntityHex(device.entity)) \(NameToString(device.cls)) at \(at.X) \(at.Y) \(at.Z) status \(TandemDevices.StatusOf(ps)) flags \(TandemDevices.FlagsOf(ps)) value \(TandemDevices.ValueOf(ps))");
        count += 1;
      }
    }
    return count;
  }

  // (test) "device crowd N KIND|ENTITY [M [RECORD [TURN]]]": N gangers (3),
  // brain on, M m (12) from the nearest device of a kind within 200 m (or
  // that entity), 2 m apart, facing it, on our V's side turned TURN° (0)
  // or, if they could not
  // walk to the device from there, the nearest side they can (turned 30°
  // at a time; CrowdSpots): NPCs our game runs for a distraction to pull
  // over (tagged Tandem.Test: test reset clears them). A lure's
  // investigator walks to the device's investigation spot; one behind a
  // wall only turns (pair-device-distract's guest crowd, 8 m from the
  // vending machine on the far side of V's apartment wall in H10, never
  // came, 2026-12-06; research §13.205). Nor across a lift's landing: a
  // passenger stepping out as the walk sets off holds that lane and the
  // walk ends at once (the host's crowd by H10's lift, 2026-12-06); when
  // every side passes a lift door, the first side as before. TURN keeps a
  // crowd out of another's lane: a guest's crowd 3 m behind the host's
  // (whose NPCs stand there as proxies) never walked (research §13.205).
  private func CrowdCommand(count: Int32, kind: String, far: Float, record: String, from: Float) -> Void {
    let game = this.GetGameInstance();
    let distance = 200.0;
    let device = this.ByHex(kind);
    if !IsDefined(device) {
      device = this.Nearest(kind, distance);
    }
    let body = IsDefined(device) ? GameInstance.FindEntityByID(game, device.entity) as GameObject : null;
    let player = GetPlayer(game);
    if !IsDefined(body) || !IsDefined(player) {
      TandemNative.Log(s"devices: no \(kind) within 200 m for a crowd");
      return;
    }
    let there = body.GetWorldPosition();
    let out = player.GetWorldPosition() - there;
    out.Z = 0.0;
    out = Vector4.Length(out) > 0.1 ? Vector4.Normalize(out) : Vector4(1.0, 0.0, 0.0, 0.0);
    out = Vector4.RotByAngleXY(out, from);
    let goal = TandemDevices.InvestigationSpot(body as Device);
    let doors = this.LiftDoorsNear(there, far + 6.0);
    let turned = 0.0;
    let spots = TandemDevices.CrowdSide(body, out, far, count, goal, doors, turned);
    if ArraySize(spots) == 0 && ArraySize(doors) > 0 {
      TandemNative.Log(s"devices: every side of \(TandemDevices.Name(device)) \(far) m off walks past one of \(ArraySize(doors)) lift door(s): a crowd's walk past one");
      ArrayClear(doors);
      spots = TandemDevices.CrowdSide(body, out, far, count, goal, doors, turned);
    }
    if ArraySize(spots) == 0 {
      TandemNative.Log(s"devices: no side of \(TandemDevices.Name(device)) \(far) m off from which a crowd walks to it");
      return;
    }
    out = Vector4.RotByAngleXY(out, turned);
    let facing = Quaternion.BuildFromDirectionVector(Vector4(-out.X, -out.Y, 0.0, 0.0), Vector4(0.0, 0.0, 1.0, 0.0));
    let who = StrLen(record) > 0 ? TDBID.Create(record) : t"Character.kab_tyger_claws_biker1_ranged1_saratoga_ma";
    let n = 0;
    while n < count {
      let spec = new DynamicEntitySpec();
      spec.recordID = who;
      spec.position = spots[n];
      spec.orientation = facing;
      spec.alwaysSpawned = true;
      spec.persistState = false;
      spec.persistSpawn = false;
      spec.spawnInView = true;
      spec.active = true;
      ArrayPush(spec.tags, n"Tandem.Test");
      let id = TandemEntities.Create(spec);
      let at = spots[n];
      TandemNative.Log(s"devices: crowd body \(n + 1) of \(count): \(EntityID.ToDebugStringDecimal(id)) at \(at.X) \(at.Y) \(at.Z)");
      n += 1;
    }
    TandemNative.Log(s"devices: a crowd of \(count) \(far) m from \(TandemDevices.Name(device)), \(from + turned)° from our V's side, clear of \(ArraySize(doors)) lift door(s)");
  }

  // A crowd's spots on the first side, from `side` turned 0°, then -30° and
  // 30°, -60° and 60°… to -180°, where CrowdSpots finds them; `turned` the
  // turn (none: empty).
  public static func CrowdSide(body: ref<GameObject>, side: Vector4, far: Float, count: Int32, goal: Vector4, doors: array<Vector4>, out turned: Float) -> array<Vector4> {
    let spots: array<Vector4>;
    let turn = 0;
    while turn < 12 && ArraySize(spots) == 0 {
      turned = Cast<Float>((turn + 1) / 2) * (turn % 2 == 0 ? 30.0 : -30.0);
      spots = TandemDevices.CrowdSpots(body, Vector4.RotByAngleXY(side, turned), far, count, goal, doors);
      turn += 1;
    }
    return spots;
  }

  // Where the lift doors of our world stand within `radius` m of `at`
  // (every floor's): the street's lift passengers step out there.
  private func LiftDoorsNear(at: Vector4, radius: Float) -> array<Vector4> {
    let doors: array<Vector4>;
    let game = this.GetGameInstance();
    for device in this.m_devices {
      let door = this.StateOf(device) as DoorControllerPS;
      let body = device.attached && IsDefined(door) && door.IsLiftDoor() ? GameInstance.FindEntityByID(game, device.entity) : null;
      if IsDefined(body) {
        let where = body.GetWorldPosition();
        if Vector4.Distance(where, at) < radius {
          ArrayPush(doors, where);
        }
      }
    }
    return doors;
  }

  // (test) "device hack HACK [KIND [S]]": our V's quickhack on the nearest
  // device of a kind within 40 m, as its own quickhack plays it on its state
  // (no RAM, no XP: the menu's upload is not run). HACK: distract (any),
  // glitch (tv: the blinding message), overload (generator), activate
  // (activated), blast and noise (radio). S: its length, else its own. Its
  // Notify tells the session.
  // (test) device pause | resume: the nearest lift held on its way, or let
  // go, as a quest does (QuestStopElevator, QuestResumeElevator: q001's
  // megabuilding lift).
  private func PauseCommand(pause: Bool) -> Void {
    let distance = 200.0;
    let device = this.Nearest("lift", distance);
    let ps = IsDefined(device) ? this.StateOf(device) : null;
    if !IsDefined(ps) {
      TandemNative.Log("devices: no lift within 200 m");
      return;
    }
    let did = this.Quest(ps, pause ? n"QuestStopElevator" : n"QuestResumeElevator");
    let how = pause ? "paused" : "resumed";
    TandemNative.Log(s"devices: lift \(TandemDevices.Name(device)) \(how) as a quest does (\(did))");
  }

  private func HackCommand(hack: String, kind: String, length: Float) -> Void {
    let code = -1;
    let record = TDBID.None();
    let program = TDBID.None();
    let fallback = "any";
    if Equals(hack, "distract") {
      code = 0;
      record = t"DeviceAction.MalfunctionClassHack";
    } else if Equals(hack, "glitch") {
      code = 1;
      record = t"DeviceAction.GlitchScreenBlind";
      program = t"QuickHack.BlindHack";
      fallback = "tv";
    } else if Equals(hack, "overload") {
      code = 2;
      record = t"DeviceAction.OverloadClassHack";
      fallback = "generator";
    } else if Equals(hack, "activate") {
      code = 3;
      fallback = "activated";
    } else if Equals(hack, "blast") || Equals(hack, "noise") {
      code = Equals(hack, "blast") ? 4 : 5;
      fallback = "radio";
    }
    if code < 0 {
      TandemNative.Log(s"devices: unknown hack: \(hack)");
      return;
    }
    let what = StrLen(kind) > 0 ? kind : fallback;
    let distance = 40.0;
    let device = this.ByHex(what);
    if !IsDefined(device) {
      device = this.Nearest(what, distance);
    }
    let ps = IsDefined(device) ? this.StateOf(device) : null;
    let player = GetPlayer(this.GetGameInstance());
    if !IsDefined(ps) || !IsDefined(player) {
      TandemNative.Log(s"devices: no \(what) within 40 m to hack");
      return;
    }
    let action = TandemDevices.HackAction(ps, code, record, program, 0.0);
    // Its own length, as the device's quickhack menu would give it (at once
    // for an activation, a radio's blast).
    let seconds = code == 3 || code == 4 ? 0.0 : ps.GetDistractionDuration(action);
    if code == 2 && !IsDefined(ps as FuseBoxControllerPS) {
      seconds = 0.0;
    }
    if length > 0.0 {
      seconds = length;
    }
    action.SetDurationValue(seconds);
    action.SetExecutor(player);
    TandemNative.Log(s"devices: hack \(hack) \(TandemDevices.Name(device)) at \(distance) m: \(seconds) s, by our V");
    // As the wheel would have it: its investigators listed first (RunHack).
    this.RunHack(device, ps, action, code, this.m_now, this.m_now + seconds, "");
  }

  // (test) "device upload [KIND]": our V's distraction on the nearest device of
  // a kind within 40 m as the wheel runs it, its upload with it (no RAM asked).
  private func UploadCommand(kind: String) -> Void {
    let distance = 40.0;
    let device = this.Nearest(StrLen(kind) > 0 ? kind : "any", distance);
    let ps = IsDefined(device) ? this.StateOf(device) : null;
    let player = GetPlayer(this.GetGameInstance());
    if !IsDefined(ps) || !IsDefined(player) {
      TandemNative.Log("devices: no device within 40 m to upload to");
      return;
    }
    let action = TandemDevices.HackAction(ps, 0, t"DeviceAction.MalfunctionClassHack", TDBID.None(), 0.0);
    action.RegisterAsRequester(device.entity);
    action.SetExecutor(player);
    action.SetAsQuickHack();
    action.SetCanSkipPayCost(true);
    action.ProcessRPGAction(this.GetGameInstance());
    TandemNative.Log(s"devices: upload to \(TandemDevices.Name(device)) at \(distance) m: \(action.GetActivationTime()) s, by our V");
  }

  // (test) Our V `beside` m (1.5 when 0 or less) from `object`, on our side
  // of it, at its height (device goto, device find): where it goes. `guess`:
  // a search's (find_spot), which tries another place when nothing is there.
  private func GoBeside(object: ref<GameObject>, beside: Float, guess: Bool) -> Vector4 {
    let game = this.GetGameInstance();
    let player = GetPlayer(game);
    let metres = beside > 0.0 ? beside : 1.5;
    let there = object.GetWorldPosition();
    let back = player.GetWorldPosition() - there;
    back.Z = 0.0;
    let far = Vector4.Length(back);
    let to = far > 0.1 ? there + back * (metres / far) : there + Vector4(metres, 0.0, 0.0, 0.0);
    to.W = 1.0;
    TandemTravel.ExpectMove(game, to);
    GameInstance.GetTeleportationFacility(game).Teleport(player, to, player.GetWorldOrientation().ToEulerAngles());
    if guess {
      TandemLanding.GuardGuess(game, to, "a test's device search");
    } else {
      TandemLanding.Guard(game, to, "a test's device goto", true, 0u);
    }
    return to;
  }

  // (test) device find KIND [M [D]]: the devices of a kind in the game's own
  // entity list and the targeting system's round our V, within M m (1000),
  // followed here or not yet: their count, the nearest and where it stands;
  // with D, our V goes D m from that one (as device goto).
  // find_spot (tools/scenario.sh) goes there when no place it tries has one
  // within 200 m (no fixture or pin had a mine: pair-devices-mine, b32).
  // Entity queries, no ray (as props find, Props.reds).
  // script logic: a test command's search, engine queries only.
  private func FindCommand(kind: String, radius: Float, beside: Float) -> Void {
    let game = this.GetGameInstance();
    let player = GetPlayer(game);
    if !IsDefined(player) || Equals(kind, "") {
      TandemNative.Log("devices: find: no V, or no kind (device find KIND [M])");
      return;
    }
    let reach = radius > 0.0 ? radius : 1000.0;
    let here = player.GetWorldPosition();
    let all = GameInstance.GetEntityList(game);
    let targeted = player.GetEntitiesAroundObject(reach);
    for entity in targeted {
      ArrayPush(all, entity);
    }
    let seen: array<Uint64>;
    let found = 0;
    let nearest = "none";
    let nearestAt = reach + 1.0;
    let best: ref<Device>;
    for entity in all {
      let device = entity as Device;
      if IsDefined(device) {
        let id = device.GetEntityID();
        let hash = EntityID.ToHash(id);
        let at = device.GetWorldPosition();
        let distance = Vector4.Distance(here, at);
        let ps = device.GetDevicePS();
        if distance <= reach && !ArrayContains(seen, hash) && IsDefined(ps) {
          ArrayPush(seen, hash);
          if TandemDevices.IsKind(ps, kind) {
            found += 1;
            if distance < nearestAt {
              nearestAt = distance;
              best = device;
              nearest = s"\(TandemNative.EntityHex(id)) \(NameToString(device.GetClassName())) at \(FloatToStringPrec(distance, 1)) m (\(at.X) \(at.Y) \(at.Z))";
            }
          }
        }
      }
    }
    TandemNative.Log(s"devices: find \(kind) within \(reach) m: \(ArraySize(seen)) devices, \(found) of the kind, nearest \(nearest)");
    if beside > 0.0 && IsDefined(best) {
      let to = this.GoBeside(best, beside, true);
      TandemNative.Log(s"devices: find: at \(beside) m from \(TandemNative.EntityHex(best.GetEntityID())): (\(to.X), \(to.Y), \(to.Z))");
    }
  }

  public func Command(command: String) -> Void {
    let words = StrSplit(command, " ");
    let verb = ArraySize(words) > 1 ? words[1] : "";
    let arg = ArraySize(words) > 2 ? words[2] : "";
    if Equals(verb, "") {
      let attached = 0;
      let known = 0;
      let kept = 0;
      for device in this.m_devices {
        attached += device.attached ? 1 : 0;
        known += device.known ? 1 : 0;
        kept += device.kept ? 1 : 0;
      }
      TandemNative.Log(s"devices: \(ArraySize(this.m_devices)) followed, \(attached) in our world, \(known) the session's, \(kept) with our own state kept");
      return;
    }
    if Equals(verb, "hack") {
      this.HackCommand(arg, ArraySize(words) > 3 ? words[3] : "", ArraySize(words) > 4 ? StringToFloat(words[4]) : 0.0);
      return;
    }
    if Equals(verb, "upload") {
      this.UploadCommand(arg);
      return;
    }
    if Equals(verb, "find") {
      this.FindCommand(arg, ArraySize(words) > 3 ? StringToFloat(words[3]) : 1000.0, ArraySize(words) > 4 ? StringToFloat(words[4]) : 0.0);
      return;
    }
    if Equals(verb, "lift") {
      let distance = 200.0;
      let near = this.Nearest("lift", distance);
      let entity = IsDefined(near) ? near.entity : EntityID.FromHash(0ul);
      this.Lifts().Command(entity, arg, ArraySize(words) > 3 ? words[3] : "");
      return;
    }
    if Equals(verb, "pause") || Equals(verb, "resume") {
      this.PauseCommand(Equals(verb, "pause"));
      return;
    }
    if Equals(verb, "crowd") {
      this.CrowdCommand(StringToInt(arg, 3), ArraySize(words) > 3 ? words[3] : "any", ArraySize(words) > 4 ? StringToFloat(words[4]) : 12.0, ArraySize(words) > 5 ? words[5] : "", ArraySize(words) > 6 ? StringToFloat(words[6]) : 0.0);
      return;
    }
    let kind = arg;
    let number = 0;
    if Equals(verb, "floor") {
      kind = "lift";
      number = Equals(arg, "other") ? -1 : StringToInt(arg, 0);
    } else if Equals(verb, "station") {
      kind = "radio";
      number = StringToInt(arg, 0);
    } else if Equals(verb, "explode") && Equals(arg, "") {
      kind = "barrel";
    } else if (Equals(verb, "open") || Equals(verb, "close") || Equals(verb, "lock") || Equals(verb, "unlock")) && Equals(arg, "") {
      kind = "door";
    }
    let what = Equals(kind, "") ? "device" : kind;
    // tell names the same device near found (devices-barrel: near found one
    // 42 m away, tell then none within 40 m); a lift's floor too, from its
    // cabin (the partner rode 47.7 m down from the lift's controller, then
    // found none within 40 m, pair-devices-lift 2026-11-28).
    let distance = Equals(verb, "near") || Equals(verb, "goto") || Equals(verb, "tell") || Equals(verb, "floor") ? 200.0 : 40.0;
    let range = distance;
    let device = this.Nearest(kind, distance);
    if !IsDefined(device) {
      TandemNative.Log(s"devices: no \(what) within \(range) m");
      return;
    }
    let ps = this.StateOf(device);
    let status = TandemDevices.StatusOf(ps);
    let flags = TandemDevices.FlagsOf(ps);
    let value = TandemDevices.ValueOf(ps);
    if Equals(verb, "near") {
      // Where it stands (street park puts a car beside a mine without
      // walking our V into its trigger).
      let found = GameInstance.FindEntityByID(this.GetGameInstance(), device.entity) as GameObject;
      let place = IsDefined(found) ? found.GetWorldPosition() : Vector4(0.0, 0.0, 0.0, 0.0);
      TandemNative.Log(s"devices: nearest \(what) \(TandemDevices.Name(device)) at \(distance) m: \(TandemDevices.Describe(status, flags, value)); at (\(place.X), \(place.Y), \(place.Z))");
      return;
    }
    if Equals(verb, "goto") {
      // Beside it (1.5 m, or the metres given: goto KIND M), on our side
      // of it, at its height; "goto KIND M try": a search's guess.
      let object = GameInstance.FindEntityByID(this.GetGameInstance(), device.entity) as GameObject;
      let to = this.GoBeside(object, ArraySize(words) > 3 ? StringToFloat(words[3]) : 1.5, ArraySize(words) > 4 && Equals(words[4], "try"));
      TandemNative.Log(s"devices: at \(what) \(TandemDevices.Name(device)): (\(to.X), \(to.Y), \(to.Z)), \(TandemDevices.Describe(status, flags, value))");
      return;
    }
    let want = flags;
    if Equals(verb, "open") {
      want = TandemDevices.With(TandemDevices.Without(TandemDevices.Without(flags, TandemDevices.BitLocked()), TandemDevices.BitSealed()), TandemDevices.BitOpen());
    } else if Equals(verb, "close") {
      want = TandemDevices.Without(flags, TandemDevices.BitOpen());
    } else if Equals(verb, "lock") {
      want = TandemDevices.With(TandemDevices.Without(flags, TandemDevices.BitOpen()), TandemDevices.BitLocked());
    } else if Equals(verb, "unlock") {
      want = TandemDevices.Without(flags, TandemDevices.BitLocked());
    } else if Equals(verb, "on") {
      status = 1;
    } else if Equals(verb, "off") {
      status = 0;
    } else if Equals(verb, "explode") {
      want = TandemDevices.With(flags, TandemDevices.BitExploded());
    } else if Equals(verb, "break") {
      want = TandemDevices.With(flags, TandemDevices.BitBroken());
    } else if Equals(verb, "mend") {
      want = TandemDevices.Without(flags, TandemDevices.BitBroken());
    } else if Equals(verb, "distract") {
      want = TandemDevices.With(flags, TandemDevices.BitGlitching());
    } else if Equals(verb, "friendly") {
      want = TandemDevices.With(flags, TandemDevices.BitFriendly());
    } else if Equals(verb, "hostile") {
      // Its Friendly Mode over: no longer turned, nor hacked (a camera that
      // was off stayed "switched off by a quickhack", marked, 2026-11-28).
      want = TandemDevices.Without(TandemDevices.Without(flags, TandemDevices.BitFriendly()), TandemDevices.BitHacked());
    } else if Equals(verb, "floor") || Equals(verb, "station") {
      // floor other: the ground floor, or the one above it when it is there.
      value = number >= 0 ? number : (value == 0 ? 1 : 0);
    } else if Equals(verb, "tell") {
      TandemNative.ReportDevice(device.entity, device.cls, status, flags, value, this.m_you);
      TandemNative.Log(s"devices: told the session of \(what) \(TandemDevices.Name(device)): \(TandemDevices.Describe(status, flags, value))");
      return;
    } else {
      TandemNative.Log(s"devices: unknown command: \(command)");
      return;
    }
    TandemNative.Log(s"devices: \(verb) \(TandemDevices.Name(device)) at \(distance) m: to \(TandemDevices.Describe(status, want, value))");
    // As our V would have: it changes here, and the next look tells the
    // session (a report on the host, a request from a guest).
    this.Apply(device, ps, status, want, value, false, 0u);
    device.dirty = true;
    this.m_dirty = true;
  }
}

// Every device that comes into the world, and goes. These run as the world
// streams in, on job threads during a load: queued only (no script state
// touched here), taken by TandemDevices.Drain on the game thread's tick.
@wrapMethod(Device)
protected cb func OnGameAttached() -> Bool {
  let result = wrappedMethod();
  TandemStreaming.QueueStreamed(TandemStreamKind.Device(), this.GetEntityID(), n"None", true);
  return result;
}

@wrapMethod(Device)
protected cb func OnDetach() -> Bool {
  TandemStreaming.QueueStreamed(TandemStreamKind.Device(), this.GetEntityID(), n"None", false);
  return wrappedMethod();
}

// Every action a device's state handles ends here (players, quickhacks,
// quests, other devices), streamed in or not: queued as above.
@wrapMethod(ScriptableDeviceComponentPS)
protected func Notify(notifier: ref<ActionNotifier>, action: ref<ScriptableDeviceAction>) -> Void {
  wrappedMethod(notifier, action);
  TandemDevices.QueueTouched(this);
  TandemDevices.QueueHack(this, action);
}

// A lure's investigation ending, in the debug log: how (its behaviour's
// status: 1 success, the subtree left; 2 failure, ReactionManagerTask had
// no reaction to start or the exit flag was raised, final.reds (2.50):471158),
// whether a reaction waits (desired) and the NPC's state. The guest's own
// NPCs called by its own lure voiced stlh_curious (the startup of the
// look, its HearDeviceNoise actions) and had no reaction 3 s after it,
// where the host's looked for 5.6 s and one walked (research §13.205).
// job thread safe: it reads and writes a log line, no state of ours
@wrapMethod(ReactionManagerComponent)
protected cb func OnReactionBehaviorStatus(evt: ref<ReactionBehaviorStatus>) -> Bool {
  let active = this.m_activeReaction;
  if TandemNative.IsStarted() && IsDefined(evt) && NotEquals(evt.status, AIbehaviorUpdateOutcome.IN_PROGRESS) && IsDefined(active) && Equals(active.reactionBehaviorName, gamedataOutput.DeviceInvestigate) {
    let flag = this.GetPuppetReactionBlackboard().GetBool(GetAllBlackboardDefs().PuppetReaction.exitReactionFlag);
    let here = this.GetOwner().GetWorldPosition();
    let source = active.stimSource;
    TandemNative.LogDebug(s"devices: npc \(EntityID.ToDebugStringDecimal(this.GetOwner().GetEntityID())) ends its DeviceInvestigate: status \(EnumInt(evt.status)), its data \(IsDefined(evt.reactionData)), a reaction desired \(IsDefined(this.m_desiredReaction)), pending \(IsDefined(this.m_pendingReaction)), exit flag \(flag), \(EnumValueToString("gamedataNPCHighLevelState", Cast<Int64>(EnumInt(this.m_highLevelState)))), its stim source \(Vector4.Distance(source, here)) m off (\(source.X) \(source.Y) \(source.Z))");
  }
  return wrappedMethod(evt);
}

// A device's action reaching its entity, in the debug log when it carries
// a stimulus (a distraction's start: the state sets CanTriggerStim,
// OnQuickHackDistraction): Device.OnPerformedAction then broadcasts the
// area effect matching it (TriggerAreaEffectDistractionByAction). No NPC
// of either game reacted to a street vending machine's distraction, none
// with a stim target (pair-device-distract, 2026-12-21): whether it went
// out, below.
// job thread safe: it reads and writes a log line, no state of ours
@wrapMethod(Device)
protected cb func OnPerformedAction(evt: ref<PerformedAction>) -> Bool {
  let action: ref<ScriptableDeviceAction> = null;
  if IsDefined(evt) {
    action = evt.m_action as ScriptableDeviceAction;
  }
  if TandemNative.IsStarted() && IsDefined(action) && action.CanTriggerStim() {
    let mapper = this.GetFxResourceMapper();
    let index = IsDefined(mapper) ? mapper.GetAreaEffectDataIndexByAction(action) : -2;
    TandemNative.LogDebug(s"devices: \(TandemNative.EntityHex(this.GetEntityID())) performs \(NameToString(action.GetClassName())) with a stimulus: its area effect \(index) (-1: none matches, -2: no effect mapper), executor \(IsDefined(action.GetExecutor()))");
  }
  return wrappedMethod(evt);
}

// The distraction's broadcast itself, in the debug log: its type, reach
// and life, who broadcasts it (the effect's stimSource node, else the
// device's stim target) and whether that has a broadcaster (none: nothing
// goes out), its investigation points (the walk's end).
// job thread safe: it reads and writes a log line, no state of ours
@wrapMethod(Device)
protected final func TriggerArreaEffectDistraction(effectData: ref<AreaEffectData>, opt executor: ref<GameObject>) -> Void {
  if TandemNative.IsStarted() && IsDefined(effectData) {
    let from = this.GetEntityFromNode(effectData.stimSource) as GameObject;
    let node = IsDefined(from);
    if !node {
      from = this.GetStimTarget();
    }
    let spots = this.GetNodePosition(effectData.investigateSpot);
    TandemNative.LogDebug(s"devices: \(TandemNative.EntityHex(this.GetEntityID())) broadcasts \(EnumValueToString("DeviceStimType", Cast<Int64>(EnumInt(effectData.stimType)))) over \(effectData.stimRange) m for \(effectData.stimLifetime) s from \(node ? "its stim source node" : IsDefined(from) ? NameToString(from.GetClassName()) : "nothing"), a broadcaster \(IsDefined(from) && IsDefined(from.GetStimBroadcasterComponent())), \(ArraySize(spots)) investigation point(s), executor \(IsDefined(executor))");
  }
  wrappedMethod(effectData, executor);
}

// A guest's barrel, set off on the host's copy from its puppet: what
// ExplosiveDevice.OnForceDetonate does (final.reds:120801), with the V's
// puppet as the instigator of its death and its blast instead of the
// barrel itself.
@addMethod(ExplosiveDevice)
public final func TandemDetonate(instigator: ref<GameObject>) -> Void {
  GameInstance.GetStatPoolsSystem(this.GetGame()).RequestSettingStatPoolValue(Cast<StatsObjectID>(this.GetEntityID()), gamedataStatPoolType.Health, 0.0, instigator, false);
  this.StartExplosionPipeline(instigator);
}

// An explosive the host's record says went up, standing whole in front of
// us (a late joiner's or a resync's record): what a whole one has running
// stopped (as its own explosion stops them: Explode, HandleDeath), then the
// look the engine gives one that streams in exploded
// (ResolveGameplayState: ToggleVisibility(false): mesh and collider off,
// its exploded appearance, no gameplay role, disabled). No attack, no
// physics pulse, no VFX. True when its mesh is off (read back). On the
// tick only (TandemDevices.Apply).
@addMethod(ExplosiveDevice)
public final func TandemShowExploded() -> Bool {
  this.KillAllFxInstances();
  this.EffectsOnStartStop(true);
  if NotEquals(this.m_loopAudioEvent, n"None") {
    GameObject.StopSoundEvent(this, this.m_loopAudioEvent);
  }
  if IsDefined(this.m_distractionCollider) {
    this.m_distractionCollider.Toggle(false);
  }
  this.RemoveEnvironmentalHazardStimuli();
  let light = new ChangeLightEvent();
  light.settings.strength = 0.0;
  light.settings.color = Color(Cast<Uint8>(0), Cast<Uint8>(0), Cast<Uint8>(0), Cast<Uint8>(0));
  this.QueueEvent(light);
  this.ToggleVisibility(false);
  return !IsDefined(this.m_mesh) || !this.m_mesh.IsEnabled();
}

// Its look before its explosion's (an exploded appearance some have),
// kept for TandemShowWhole.
@addField(ExplosiveDevice)
public let tandemWholeLook: CName;

// The wreck its explosion made of it, undone in place (ToggleVisibility's
// toggles the other way, without its ForceDisableDevice: the status is the
// record's, Apply's ForceEnabled): its mesh and collider, the wreck's parts
// off, its look before, its gameplay role (its icon), its health, and its
// whole state's light and hints (ResolveGameplayState, not exploded). True:
// its mesh shows.
@addMethod(ExplosiveDevice)
public final func TandemShowWhole() -> Bool {
  if IsDefined(this.m_mesh) {
    this.m_mesh.Toggle(true);
  }
  if IsDefined(this.m_collider) {
    this.m_collider.Toggle(true);
  }
  for part in this.m_componentsON {
    if IsDefined(part) {
      part.Toggle(false);
    }
  }
  for part in this.m_componentsOFF {
    if IsDefined(part) {
      part.Toggle(true);
    }
  }
  if this.m_switchAppearanceOnExplosion && IsNameValid(this.tandemWholeLook) {
    this.ScheduleAppearanceChange(this.tandemWholeLook);
  }
  this.SetGameplayRole(this.DeterminGameplayRole());
  GameInstance.GetStatPoolsSystem(this.GetGame()).RequestSettingStatPoolMaxValue(Cast<StatsObjectID>(this.GetEntityID()), gamedataStatPoolType.Health, null);
  this.ResolveGameplayState();
  return IsDefined(this.m_mesh) && this.m_mesh.IsEnabled();
}

// The look it had before its explosion's appearance: kept on itself.
// job thread safe: it reads its own appearance, writes only its own field and calls the wrapped method
@wrapMethod(ExplosiveDevice)
protected func ToggleVisibility(visible: Bool) -> Void {
  if !visible && !IsNameValid(this.tandemWholeLook) {
    this.tandemWholeLook = this.GetCurrentAppearanceName();
  }
  wrappedMethod(visible);
}

// A disposal container's uses as the session has them (its setup's count,
// which each body put in takes one of).
@addMethod(DisposalDeviceControllerPS)
public final func TandemSetUses(uses: Int32) -> Void {
  this.m_DisposalDeviceSetup.m_numberOfUses = uses;
}

// ...and its look: the light, and a full one's closed door and frost as the
// game gives one that streams in used (InitializeAlreadyUsedDevice); a body
// put in just now (live) closes it as the game's own disposal does.
@addMethod(DisposalDevice)
public final func TandemShowUses(live: Bool) -> Void {
  let ps = this.GetDevicePS();
  if ps.GetNumberOfUses() <= 0 && !ps.HasQuickHackDistraction() {
    if live {
      this.PlayTransformAnim(n"close");
      this.PlayEffect(n"freeze", n"fridge");
    } else {
      this.InitializeAlreadyUsedDevice();
    }
  } else if ps.GetNumberOfUses() > 0 {
    GameObjectEffectHelper.StopEffectEvent(this, n"freeze");
  }
  this.UpdateLightAppearance();
  this.SendRefreshInteractionEvent();
}

// (test) Its look: wreck (mesh off) or whole.
@addMethod(ExplosiveDevice)
public final func TandemLook() -> String {
  return IsDefined(this.m_mesh) && this.m_mesh.IsEnabled() ? "whole" : "wreck";
}

// An explosive that went up says so on its state from its entity, with no
// action: caught here.
@wrapMethod(ExplosiveDeviceControllerPS)
public final func SetExplodedState(state: Bool) -> Void {
  wrappedMethod(state);
  TandemDevices.QueueTouched(this);
}

// An overload ends by killing the NPC in its device's workspot (a netrunner
// in its chair). A proxy's NPC is its owner's game's to kill: that game
// plays the same overload (PlayHack), and ours shows the death it says.
// job thread safe: it only reads (the workspot's user, whether it is a proxy) and calls the wrapped method or not
@wrapMethod(Device)
protected final func KillNPCWorkspotUser(killDelay: Float) -> Void {
  if TandemNative.IsStarted() {
    let npc = GameInstance.GetWorkspotSystem(this.GetGame()).GetDeviceUser(this.GetEntityID());
    if IsDefined(npc) && TandemPresence.IsNpcProxy(npc.GetEntityID()) {
      return;
    }
  }
  wrappedMethod(killDelay);
}

// ---- a camera or turret turned, on its entity (TandemDevices.KeepFriendly) ----

// When we last asked the game to turn it for our V (engine time).
@addField(SensorDevice)
public let m_tandemBefriendAt: Float;

// Turned (its state says so) yet hostile to our V: the game's own Friendly
// Mode on it (SetDeviceAttitude, as the quickhack's ForceIgnoreTargets
// becomes: SensorDevice.SetDeviceFriendly makes it friendly to the local
// player, its group the player's, its senses off our V); asked again 2 s
// later at most (fresh: not yet friendly to our V is enough). Each puppet
// it holds another attitude to then gets the one it has to our V, and its senses
// drop the puppet (SetDetectionOverwrite, as SetDeviceFriendly does for our
// V). 1: our V asked, 2: puppets turned, 3: both, 0: nothing to do. On the
// tick only.
@addMethod(SensorDevice)
public func TandemKeepFriendly(puppets: array<ref<GameObject>>, fresh: Bool) -> Int32 {
  let did = 0;
  let ps = this.GetDevicePS();
  let player = GetPlayer(this.GetGame());
  if !IsDefined(ps) || !IsDefined(player) {
    return 0;
  }
  let toV = GameObject.GetAttitudeTowards(this, player);
  if Equals(toV, EAIAttitude.AIA_Hostile) || (fresh && NotEquals(toV, EAIAttitude.AIA_Friendly)) {
    let now = EngineTime.ToFloat(GameInstance.GetEngineTime(this.GetGame()));
    if fresh || this.m_tandemBefriendAt == 0.0 || now - this.m_tandemBefriendAt >= 2.0 || now < this.m_tandemBefriendAt {
      this.m_tandemBefriendAt = now;
      let attitude = ps.ActionSetDeviceAttitude();
      attitude.Attitude = EAIAttitude.AIA_Friendly;
      attitude.Repeat = false;
      ps.ExecutePSAction(attitude, ps);
      did += 1;
    }
    toV = EAIAttitude.AIA_Friendly;
  }
  let mine = this.GetAttitudeAgent();
  if !IsDefined(mine) {
    return did;
  }
  let turned = false;
  for puppet in puppets {
    let theirs = puppet.GetAttitudeAgent();
    // Not only a hostile one: a guest's copy of the host's camera was
    // neutral to the host's puppet and stayed so, while friendly to the
    // guest's V (pair-devices-camera, 2026-11-28).
    if IsDefined(theirs) && NotEquals(mine.GetAttitudeTowards(theirs), toV) {
      mine.SetAttitudeTowards(theirs, toV);
      if IsDefined(this.m_senseComponent) {
        this.m_senseComponent.SetDetectionOverwrite(puppet.GetEntityID());
      }
      turned = true;
    }
  }
  if turned {
    // A puppet it followed (a guest's copy had it: Turrets.reds, TandemEngage)
    // is no target any more.
    let followed = this.GetCurrentlyFollowedTarget();
    for puppet in puppets {
      if IsDefined(followed) && followed == puppet {
        this.LoseTarget(puppet, true);
      }
    }
    this.ReevaluateTargets();
    did += 2;
  }
  return did;
}

// Its own side again (the session's word cleared the turn): its security
// system's group, as the game puts it back when that system is enabled
// again (SensorDevice.OnSecuritySystemEnabled), else the group it had
// before it was turned (SetDeviceFriendly cached it); that group's attitude
// to our V and to each puppet; its senses back on them; its sense preset,
// aim assist and lights as before it was turned. On the tick only.
@addMethod(SensorDevice)
public func TandemUnbefriend(puppets: array<ref<GameObject>>) -> Void {
  let ps = this.GetDevicePS();
  let mine = this.GetAttitudeAgent();
  let player = GetPlayer(this.GetGame());
  if !IsDefined(ps) || !IsDefined(mine) || !IsDefined(player) || !IsDefined(player.GetAttitudeAgent()) {
    return;
  }
  let security = ps.GetSecuritySystem();
  if IsDefined(security) {
    mine.SetAttitudeGroup(security.GetSecuritySystemAttitudeGroupName());
  } else if IsNameValid(this.m_initialAttitude) && NotEquals(this.m_initialAttitude, n"None") {
    mine.SetAttitudeGroup(this.m_initialAttitude);
  }
  this.m_initialAttitude = n"None";
  let relation = GameInstance.GetAttitudeSystem(this.GetGame()).GetAttitudeRelation(mine.GetAttitudeGroup(), player.GetAttitudeAgent().GetAttitudeGroup());
  mine.SetAttitudeTowards(player.GetAttitudeAgent(), relation);
  for puppet in puppets {
    let theirs = puppet.GetAttitudeAgent();
    if IsDefined(theirs) {
      mine.SetAttitudeTowards(theirs, relation);
    }
  }
  this.KeepHostilityTowardsPlayerHostiles(false);
  if TDBID.IsValid(this.m_defaultSensePreset) {
    SenseComponent.RequestPresetChange(this, this.m_defaultSensePreset, true);
  }
  this.QueueEvent(new EnableAimAssist());
  if IsDefined(this.m_senseComponent) {
    this.m_senseComponent.ReevaluateDetectionOverwrite(player);
    for puppet in puppets {
      this.m_senseComponent.ReevaluateDetectionOverwrite(puppet);
    }
  }
  // A camera's turn forced it idle for good (vanilla's OnSetDeviceAttitude
  // runs CameraTagSeenEnemies: SetIsIdleForced(true), persistent, never
  // undone, as Friendly Mode is never undone in a solo game): back on its
  // side it may lock a target again.
  ps.TandemUntag();
  this.ReevaluateTargets();
  this.DetermineLightAttitudeRefs();
  this.DetermineLightScanRefs(this.m_lightColors.red);
}

// A camera's turn undone: no longer forced idle, nor tagging enemies for
// the player (OnCameraTagSeenEnemies set both). True: it was forced idle.
// job thread safe: writes only this state's own fields
@addMethod(SensorDeviceControllerPS)
public func TandemUntag() -> Bool {
  let was = this.IsIdleForced();
  this.SetIsIdleForced(false);
  this.m_canTagEnemies = false;
  return was;
}

// Its own side (before it was turned: the group SetDeviceFriendly cached,
// else its group now) is hostile to group `ours` (our V's).
@addMethod(SensorDevice)
public func TandemOwnSideHostile(ours: CName) -> Bool {
  let group = IsNameValid(this.m_initialAttitude) && NotEquals(this.m_initialAttitude, n"None") ? this.m_initialAttitude : (IsDefined(this.GetAttitudeAgent()) ? this.GetAttitudeAgent().GetAttitudeGroup() : n"None");
  return IsNameValid(group) && NotEquals(group, n"None") && Equals(GameInstance.GetAttitudeSystem(this.GetGame()).GetAttitudeRelation(group, ours), EAIAttitude.AIA_Hostile);
}

// A turned camera or turret (its state says so: any player's doing, in any
// game) takes no V for a target in a session: our own, or a partner's
// puppet. Its entity is turned on the tick (KeepFriendly); until then (just
// streamed in) this keeps its alarm quiet. Job thread safe: it only reads.
@wrapMethod(SensorDevice)
public func SetAsIntrestingTarget(target: wref<GameObject>) -> Bool {
  if IsDefined(target) && TandemNative.IsStarted() {
    let ps = this.GetDevicePS();
    if IsDefined(ps) && TandemDevices.Turned(ps) && !ps.IsControlledByPlayer() && TandemDevices.IsAnyV(this.GetGame(), target) {
      return false;
    }
  }
  return wrappedMethod(target);
}

// What SetQuickHackEvent's handler does (OnSetWasQuickHacked), in place.
@addMethod(ScriptableDeviceComponentPS)
public func TandemSetQuickHacked(hacked: Bool) -> Void {
  this.m_wasQuickHacked = hacked;
}

// ---- a quest's attitude against a player's turn (TandemDevices.Turned) ----

// A quest forced this device's attitude group (QuestForceAttitude), and
// whether that group is friendly to the player's. Saved with the device's
// state, as IsAttitudeChanged is: a load keeps knowing whose change it was.
@addField(SensorDeviceControllerPS)
public persistent let tandemQuestAttitude: Bool;

@addField(SensorDeviceControllerPS)
public persistent let tandemQuestFriendly: Bool;

// A quest's force of the attitude group (its entity then sets the group and
// IsAttitudeChanged: SensorDevice.OnQuestForceAttitude).
// job thread safe: reads the event, the player's attitude group and the
// attitude system, writes only this state's own fields.
@wrapMethod(SensorDeviceControllerPS)
protected final func OnQuestForceAttitude(evt: ref<QuestForceAttitude>) -> EntityNotificationType {
  let group = IsDefined(evt) && IsDefined(evt.prop) ? FromVariant<CName>(evt.prop.first) : n"None";
  if IsNameValid(group) {
    TandemDevices.QuestForced(this, TandemDevices.FriendlyToPlayer(this.GetGameInstance(), group));
  }
  return wrappedMethod(evt);
}

// A player's turn (Friendly Mode, a breach's daemon, our KeepFriendly):
// whatever a quest forced before, the change is now a player's.
// job thread safe: writes only this state's own field.
@wrapMethod(SensorDeviceControllerPS)
protected func OnSetDeviceAttitude(evt: ref<SetDeviceAttitude>) -> EntityNotificationType {
  TandemDevices.PlayerTurned(this);
  return wrappedMethod(evt);
}
