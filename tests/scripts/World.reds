// A small fake world for the tests (docs/architecture/testing.md, "Running
// the scripts outside the game"): the scene's natives (the runner's,
// redscript-vm world.rs and shell/src/stubs.rs) and script fakes of the
// game's classes. A native method called on a fake (a script subclass)
// runs the fake's method of that name; a static native with no body runs
// VmStubs*.<Class>_<Method>.
//
// The names the game's natives read: "player" (PlayerSystem's local player,
// what GetPlayer returns),
// "GameInstance.<getter>" by the getter's name ("GetStatusEffectSystem"...),
// "system:<name>" (ScriptableSystemsContainer.Get), "record:<TweakDBID>"
// (TweakDBInterface.Get*Record).

// A living world's chance (live.rs), 0 to below - 1; 0 in a kind one.
native func TandemVmRoll(below: Int32) -> Int32
native func TandemVmSet(key: String, obj: ref<IScriptable>) -> Void
native func TandemVmGet(key: String) -> ref<IScriptable>
// The entity is found by FindEntityByID(id); its GetEntityID, GetWorldPosition,
// GetWorldOrientation, GetWorldForward... say these.
native func TandemVmPlace(entity: ref<Entity>, id: EntityID, position: Vector4, yaw: Float) -> Void
native func TandemVmRemove(entity: ref<Entity>) -> Void
// What Entity.QueueEvent got, in order.
native func TandemVmQueued(entity: ref<Entity>) -> array<ref<Event>>
// The clocks GetEngineTime and GetSimTime read (0 until set).
native func TandemVmSetTime(seconds: Float) -> Void
// The same, a clock past a float's precision (EngineTime is a count of
// ticks: WorldSeconds, RealSeconds read it exactly).
native func TandemVmSetTimeExact(seconds: Double) -> Void
// A tag DynamicEntitySystem's GetTagged*, IsPopulated find.
native func TandemVmTag(entity: ref<Entity>, tag: CName) -> Void
// What an object's natives answer: "record" (GetRecordID), "item"
// (ItemObject.GetItemID), "name" (IComponent.GetName), "workspot"
// (IsActorInWorkspot); and what they keep ("teleports": Teleport's count).
native func TandemVmSetNative(obj: ref<IScriptable>, key: String, value: Variant) -> Void
native func TandemVmNative(obj: ref<IScriptable>, key: String) -> Variant
// An input action as a listener gets it (ListenerAction.GetName, GetType,
// GetValue, IsAction, IsButtonJustPressed/Released).
native func TandemVmAction(name: CName, type: gameinputActionType, value: Float) -> ListenerAction

// The scene: its systems, then entities placed in it.
public abstract class VmScene {
  public static func Reset() -> Void {
    TandemVmSet("GetPhotoModeSystem", new VmPhotoMode());
    TandemVmSet("GetStatusEffectSystem", new VmStatusEffects());
    TandemVmSet("GetStatPoolsSystem", new VmStatPools());
    TandemVmSet("GetScriptableSystemsContainer", new VmSystems());
    TandemVmSet("GetPlayerSystem", new PlayerSystem());
    let level = new VmStatRecord();
    level.vmMax = 60.0;
    TandemVmSet("record:BaseStats.PowerLevel", level);
  }

  public static func Effects() -> ref<VmStatusEffects> {
    return TandemVmGet("GetStatusEffectSystem") as VmStatusEffects;
  }

  public static func Pools() -> ref<VmStatPools> {
    return TandemVmGet("GetStatPoolsSystem") as VmStatPools;
  }

  // An NPC at `position`, its health 100%.
  public static func Npc(hash: Uint64, record: TweakDBID, position: Vector4) -> ref<VmNpc> {
    let npc = new VmNpc();
    npc.vmRecord = record;
    npc.vmAttitude = new VmAttitude();
    VmScene.Character(record);
    TandemVmPlace(npc, EntityID.FromHash(hash), position, 0.0);
    VmScene.Pools().Set(EntityID.FromHash(hash), gamedataStatPoolType.Health, 100.0);
    let placed = TandemVmGet("npcs") as VmNpcList;
    if !IsDefined(placed) {
      placed = new VmNpcList();
      TandemVmSet("npcs", placed);
    }
    ArrayPush(placed.npcs, npc);
    npc.VmKeepBoard(npc.GetPuppetStateBlackboard());
    // The VM keeps no @default: ScriptedPuppet's pool setting is true.
    npc.VmBloodPool(true);
    return npc;
  }

  // A character record (TweakDBInterface.GetCharacterRecord finds it): one
  // per record id, out of the crowd until set.
  public static func Character(id: TweakDBID) -> ref<VmCharacterRecord> {
    let key = "record:" + TDBID.ToStringDEBUG(id);
    let record = TandemVmGet(key) as VmCharacterRecord;
    if !IsDefined(record) {
      record = new VmCharacterRecord();
      TandemVmSet(key, record);
    }
    return record;
  }

  // Our V: GetPlayer's answer.
  public static func Player(hash: Uint64, position: Vector4) -> ref<VmPlayer> {
    let player = new VmPlayer();
    player.vmAttitude = new VmAttitude();
    TandemVmPlace(player, EntityID.FromHash(hash), position, 0.0);
    VmScene.Pools().Set(EntityID.FromHash(hash), gamedataStatPoolType.Health, 100.0);
    TandemVmSet("player", player);
    return player;
  }

  public static func Car(hash: Uint64, record: TweakDBID, position: Vector4) -> ref<VmCar> {
    let car = new VmCar();
    car.vmRecord = record;
    TandemVmPlace(car, EntityID.FromHash(hash), position, 0.0);
    return car;
  }

  // Our V's player state machine (a blackboard of the scene's).
  public static func StateMachine() -> ref<IBlackboard> {
    return GetPlayer(GetGameInstance()).GetPlayerStateMachineBlackboard();
  }

  // A status effect record: GetStatusEffectRecord finds it.
  public static func Record(id: TweakDBID, type: gamedataStatusEffectType, tags: array<CName>) -> ref<VmEffectRecord> {
    let record = new VmEffectRecord();
    record.vmId = id;
    record.vmTags = tags;
    let typed = new VmEffectType();
    typed.vmType = type;
    record.vmType = typed;
    TandemVmSet("record:" + TDBID.ToStringDEBUG(id), record);
    return record;
  }
}

public class VmSystems extends ScriptableSystemsContainer {}

// The NPCs VmScene.Npc placed, in order.
public class VmNpcList {
  public let npcs: array<ref<VmNpc>>;
}

// The NPCs placed within range of this object, still in the scene and the
// body their id has (one placed again under its id replaces it), unless a
// test keeps one out of the list (vmUnlisted). Vanilla asks the targeting
// system, which finds nothing in a scene.
@replaceMethod(GameObject)
public final func GetNPCsAroundObject(opt range: Float) -> array<ref<NPCPuppet>> {
  let found: array<ref<NPCPuppet>>;
  let placed = TandemVmGet("npcs") as VmNpcList;
  if !IsDefined(placed) {
    return found;
  }
  let here = this.GetWorldPosition();
  for npc in placed.npcs {
    let there = npc.GetWorldPosition();
    let id = npc.GetEntityID();
    let current = GameInstance.FindEntityByID(GetGameInstance(), id);
    // A hostile world (TandemVmHostile): one there is left out for a few
    // questions, as the targeting system was seen to (#1113).
    if npc.vmMissing > 0 {
      npc.vmMissing -= 1;
    } else if TandemVmRoll(400) == 1 {
      npc.vmMissing = 1 + TandemVmRoll(8);
    }
    if npc.vmMissing == 0 && !npc.vmUnlisted && current == npc && (range <= 0.0 || Vector4.Distance(here, there) <= range) {
      ArrayPush(found, npc);
    }
  }
  return found;
}

// StatusEffectSystem: the effects on each entity.
public class VmStatusEffects extends StatusEffectSystem {
  public let vmEffects: array<ref<VmEffect>>;
  // What was asked of it, in order: "+Id" applied, "-Id" removed.
  public let vmLog: array<String>;

  public func Add(owner: EntityID, record: ref<StatusEffect_Record>, instigator: EntityID) -> ref<VmEffect> {
    let effect = new VmEffect();
    effect.vmOwner = owner;
    effect.vmRecord = record;
    effect.vmInstigator = instigator;
    ArrayPush(this.vmEffects, effect);
    return effect;
  }

  public func ApplyStatusEffect(objID: EntityID, statusEffectID: TweakDBID, opt instigatorID: TweakDBID, opt instigatorEntityID: EntityID, opt applyCount: Uint32, opt direction: Vector4, opt isSavable: Bool, opt proxyEntityID: EntityID) -> Bool {
    let record = TweakDBInterface.GetStatusEffectRecord(statusEffectID);
    if !IsDefined(record) {
      return false;
    }
    this.Add(objID, record, instigatorEntityID);
    ArrayPush(this.vmLog, "+" + TDBID.ToStringDEBUG(statusEffectID));
    return true;
  }

  public func RemoveStatusEffect(objID: EntityID, statusEffectID: TweakDBID, opt removeCount: Uint32) -> Bool {
    let i = 0;
    while i < ArraySize(this.vmEffects) {
      let effect = this.vmEffects[i];
      if effect.vmOwner == objID && effect.vmRecord.GetID() == statusEffectID {
        ArrayErase(this.vmEffects, i);
        ArrayPush(this.vmLog, "-" + TDBID.ToStringDEBUG(statusEffectID));
        return true;
      }
      i += 1;
    }
    return false;
  }

  public func HasStatusEffect(objID: EntityID, statusEffectID: TweakDBID) -> Bool {
    for effect in this.vmEffects {
      if effect.vmOwner == objID && effect.vmRecord.GetID() == statusEffectID {
        return true;
      }
    }
    return false;
  }

  public func HasOfType(objID: EntityID, type: gamedataStatusEffectType) -> Bool {
    for effect in this.vmEffects {
      let typed = effect.vmRecord.StatusEffectType();
      if effect.vmOwner == objID && IsDefined(typed) && Equals(typed.Type(), type) {
        return true;
      }
    }
    return false;
  }

  public func HasWithTag(objID: EntityID, tag: CName) -> Bool {
    for effect in this.vmEffects {
      if effect.vmOwner == objID && effect.vmRecord.GameplayTagsContains(tag) {
        return true;
      }
    }
    return false;
  }

  public func GetAppliedEffects(objID: EntityID, out appliedEffects: array<ref<StatusEffect>>) -> Void {
    ArrayClear(appliedEffects);
    for effect in this.vmEffects {
      if effect.vmOwner == objID {
        ArrayPush(appliedEffects, effect);
      }
    }
  }

  // The ids on an entity, for a test to read ("A B", "none").
  public func On(objID: EntityID) -> String {
    let out = "";
    for effect in this.vmEffects {
      if effect.vmOwner == objID {
        out += (StrLen(out) > 0 ? " " : "") + TDBID.ToStringDEBUG(effect.vmRecord.GetID());
      }
    }
    return StrLen(out) > 0 ? out : "none";
  }
}

public class VmEffect extends StatusEffect {
  public let vmOwner: EntityID;
  public let vmRecord: ref<StatusEffect_Record>;
  public let vmInstigator: EntityID;
  public let vmLeft: Float;
  public let vmStacks: Uint32;

  public func GetRemainingDuration() -> Float {
    return this.vmLeft;
  }

  public func GetStackCount() -> Uint32 {
    return this.vmStacks;
  }

  public func GetRecord() -> wref<StatusEffect_Record> {
    return this.vmRecord;
  }

  public func GetInstigatorEntityID() -> EntityID {
    return this.vmInstigator;
  }
}

public class VmEffectRecord extends StatusEffect_Record {
  public let vmId: TweakDBID;
  public let vmTags: array<CName>;
  public let vmType: ref<VmEffectType>;

  public func GetID() -> TweakDBID {
    return this.vmId;
  }

  public func GameplayTagsContains(tag: CName) -> Bool {
    return ArrayContains(this.vmTags, tag);
  }

  public func GameplayTags() -> array<CName> {
    return this.vmTags;
  }

  public func StatusEffectType() -> wref<StatusEffectType_Record> {
    return this.vmType;
  }
}

public class VmEffectType extends StatusEffectType_Record {
  public let vmType: gamedataStatusEffectType;

  public func Type() -> gamedataStatusEffectType {
    return this.vmType;
  }
}

// StatPoolsSystem: the VM keeps one value per entity and pool (world.rs:
// a pool not set is 100, a value <= 0 has reached its minimum); setting one
// is the game's own request.
public class VmStatPools extends StatPoolsSystem {
  public func Set(id: EntityID, type: gamedataStatPoolType, value: Float) -> Void {
    this.RequestSettingStatPoolValue(Cast<StatsObjectID>(id), type, value, null);
  }
}

public class VmAttitude extends AttitudeAgent {
  public let vmTowards: EAIAttitude;

  public func GetAttitudeTowards(other: ref<AttitudeAgent>) -> EAIAttitude {
    return this.vmTowards;
  }
}

public class VmCharacterRecord extends Character_Record {
  public let vmCrowd: Bool;
  public let vmChild: Bool;

  public func IsChild() -> Bool {
    return this.vmChild;
  }

  public func IsCrowd() -> Bool {
    return this.vmCrowd;
  }

  // No vendor, no type.
  public func VendorID() -> wref<Vendor_Record> {
    return null;
  }

  public func CharacterType() -> wref<NPCType_Record> {
    return null;
  }

  // No content assignment: its level as the game made it (Levels.reds).
  public func ContentAssignment() -> wref<ContentAssignment_Record> {
    return null;
  }

  // No quest affiliation; its spawn priority Regular until a test makes it
  // a story character's (vmStory: SpawnableObjectPriority.Quest).
  public let vmStory: Bool;
  public let vmPriority: ref<VmSpawnPriority>;

  public func Quest() -> wref<NPCQuestAffiliation_Record> {
    return null;
  }

  public func Priority() -> wref<SpawnableObjectPriority_Record> {
    if !IsDefined(this.vmPriority) {
      this.vmPriority = new VmSpawnPriority();
    }
    this.vmPriority.vmQuest = this.vmStory;
    return this.vmPriority;
  }
}

public class VmSpawnPriority extends SpawnableObjectPriority_Record {
  public let vmQuest: Bool;

  public func Type() -> gamedataSpawnableObjectPriority {
    return this.vmQuest ? gamedataSpawnableObjectPriority.Quest : gamedataSpawnableObjectPriority.Regular;
  }
}

// A stat's record: its maximum (BaseStats.PowerLevel's, 60, by default).
public class VmStatRecord extends Stat_Record {
  public let vmMax: Float;

  public func Max() -> Float {
    return this.vmMax;
  }
}

// The puppet state board vanilla's getters read from the field.
@addMethod(ScriptedPuppet)
public func VmKeepBoard(board: ref<IBlackboard>) -> Void {
  this.m_puppetStateBlackboard = board;
}

// Who killed it, as vanilla's GetKiller reads it.
@addMethod(ScriptedPuppet)
public func VmSetKiller(killer: ref<Entity>) -> Void {
  this.m_killer = killer;
}

// An NPC: what our scripts read of one.
public class VmNpc extends NPCPuppet {
  public let vmRecord: TweakDBID;
  // Kept out of GetNPCsAroundObject (one the targeting system does not list).
  public let vmUnlisted: Bool;
  // Left out of the next questions, a hostile world's doing.
  public let vmMissing: Int32;

  // Its blood pool setting, as SetBloodPuddleSettings' event sets it.
  public func VmBloodPool(on: Bool) -> Void {
    let evt = new SetBloodPuddleSettingsEvent();
    evt.shouldSpawnBloodPuddle = on;
    this.OnSetBloodPuddleSettingsEvent(evt);
  }
  public let vmType: gamedataNPCType;
  public let vmRarity: gamedataNPCRarity;
  public let vmBoss: Bool;
  public let vmDown: Bool;
  public let vmHighLevel: gamedataNPCHighLevelState;
  public let vmAttitude: ref<VmAttitude>;

  public func GetRecordID() -> TweakDBID {
    return this.vmRecord;
  }

  public const func IsIncapacitated() -> Bool {
    return this.vmDown;
  }

  public func GetNPCType() -> gamedataNPCType {
    return this.vmType;
  }

  public func GetNPCRarity() -> gamedataNPCRarity {
    return this.vmRarity;
  }

  public func IsBoss() -> Bool {
    return this.vmBoss;
  }

  public func GetHighLevelStateFromBlackboard() -> gamedataNPCHighLevelState {
    return this.vmHighLevel;
  }

  public func GetAttitudeAgent() -> ref<AttitudeAgent> {
    return this.vmAttitude;
  }

  public let vmSpots: ref<VmWeakspots>;

  public func GetWeakspotComponent() -> ref<WeakspotComponent> {
    return this.vmSpots;
  }

  public let vmQuest: Bool;

  public func IsQuest() -> Bool {
    return this.vmQuest;
  }

  public func IsPrevention() -> Bool {
    return false;
  }

  public let vmWoman: Bool;

  public func GetResolvedGenderName() -> CName {
    return this.vmWoman ? n"Female" : n"Male";
  }

  // Its puppet state: a board of the scene's (HighLevel 0 until set).
  public func GetPuppetStateBlackboard() -> ref<IBlackboard> {
    return GameInstance.GetBlackboardSystem(GetGameInstance()).GetLocalInstanced(this.GetEntityID(), GetAllBlackboardDefs().PuppetState);
  }
}

// An NPC's weak spots (none until set: VmNpc.vmSpots).
public class VmWeakspots extends WeakspotComponent {
  public let vmSpots: array<wref<WeakspotObject>>;

  public func GetWeakspots(out weakspots: array<wref<WeakspotObject>>) -> Void {
    weakspots = this.vmSpots;
  }
}

public class VmPlayer extends PlayerPuppet {
  public let vmAttitude: ref<VmAttitude>;
  public let vmInvisible: Bool;
  public let vmSenseType: gamedataSenseObjectType;

  // (TandemVmSetInt("our V a woman", 1), before she attaches.)
  public func GetResolvedGenderName() -> CName {
    return TandemVmGetInt("our V a woman") != 0 ? n"Female" : n"Male";
  }

  public func IsInvisible() -> Bool {
    return this.vmInvisible;
  }

  public func SetInvisible(isInvisible: Bool) -> Void {
    this.vmInvisible = isInvisible;
  }

  public func SetSenseObjectType(type: gamedataSenseObjectType) -> Void {
    this.vmSenseType = type;
  }

  public func GetAttitudeAgent() -> ref<AttitudeAgent> {
    return this.vmAttitude;
  }
}

// A vehicle: its record, whether it is driven remotely, whether it is a
// player's (the garage's).
// A car (a WheeledObject: a world vehicle Traffic.reds shares): not of the
// crowd, no panic, until set.
public class VmCarMesh extends MeshComponent {}

public class VmCar extends WheeledObject {
  public let vmRecord: TweakDBID;
  public let vmRemote: Bool;
  public let vmPlayers: Bool;
  public let vmCrowd: Bool;
  public let vmQuest: Bool;

  public func IsCrowdVehicle() -> Bool {
    return this.vmCrowd;
  }

  public func IsPerformingPanicDriving() -> Bool {
    return false;
  }

  public let vmDestroyed: Bool;

  public func IsDestroyed() -> Bool {
    return this.vmDestroyed;
  }

  public func IsQuest() -> Bool {
    return this.vmQuest;
  }

  public func IsInQuestOrScenePhysicsState() -> Bool {
    return false;
  }

  // A parked car of the crowd (its stub's class `<PARKED_CROWD>`): until set, none.
  public let vmParked: Bool;

  public func IsVehicleParked() -> Bool {
    return this.vmParked;
  }

  // Spawned by the crowd's traffic (its stub's class `<CROWD_VEHICLE>`,
  // TandemWheels.CrowdSpawned), its slot lost or not: until set, not.
  public let vmCrowdSpawned: Bool;

  public func IsPlayerMounted() -> Bool {
    return false;
  }

  public func GetRecordID() -> TweakDBID {
    return this.vmRecord;
  }

  // Its meshes (VmPaint): until set, none.
  public let vmParts: array<ref<IComponent>>;

  public func GetComponents() -> array<ref<IComponent>> {
    return this.vmParts;
  }

  // A part of its body painted so (MeshComponent.meshAppearance).
  public func VmPaint(part: CName, paint: CName) -> Void {
    let mesh = new VmCarMesh();
    TandemVmSetNative(mesh, "name", ToVariant(part));
    mesh.meshAppearance = paint;
    ArrayPush(this.vmParts, mesh);
  }

  public func IsVehicleRemoteControlled() -> Bool {
    return this.vmRemote;
  }

  // Woken for our traffic (TandemDriveOn): counted.
  public let vmWoken: Int32;

  public func PhysicsWakeUp() -> Void {
    this.vmWoken += 1;
  }

  public func GetAIComponent() -> ref<AIVehicleAgent> {
    return null;
  }

  public func GetTotalMass() -> Float {
    return 1500.0;
  }

  public func IsPlayerVehicle() -> Bool {
    return this.vmPlayers;
  }

  public let vmSiren: Bool;

  public func ToggleSiren(toggle: Bool) -> Void {
    this.vmSiren = toggle;
  }

  // No vehicle record, persistent state nor accessories here.
  public func GetRecord() -> wref<Vehicle_Record> {
    return null;
  }

  public func GetVehiclePS() -> ref<VehicleComponentPS> {
    return null;
  }

  public func GetAccessoryController() -> ref<vehicleController> {
    return null;
  }
}

// The game's static natives the fakes above answer.
public abstract class VmStubsWorld {
  // The game's clock: TandemVmSetInt("clock", seconds since day 0).
  public static func TimeSystem_GetGameTime() -> GameTime {
    return GameTime.MakeGameTime(0, 0, 0, TandemVmGetInt("clock"));
  }

  // An entity's stub (its persistent state finds none in a scene).
  public static func gameEntityStubComponentPS_GetPSComponentName() -> CName {
    return n"stub";
  }

  // Codeware's: one of the entities TandemVmTag tagged so.
  public static func DynamicEntitySystem_IsTagged(id: EntityID, tag: CName) -> Bool {
    let tagged = GameInstance.GetDynamicEntitySystem().GetTaggedIDs(tag);
    return ArrayContains(tagged, id);
  }

  public static func StatusEffectSystem_ObjectHasStatusEffect(target: wref<GameObject>, statusEffectID: TweakDBID) -> Bool {
    return IsDefined(target) && VmScene.Effects().HasStatusEffect(target.GetEntityID(), statusEffectID);
  }

  public static func StatusEffectSystem_ObjectHasStatusEffectOfType(target: wref<GameObject>, statusEffectType: gamedataStatusEffectType) -> Bool {
    return IsDefined(target) && VmScene.Effects().HasOfType(target.GetEntityID(), statusEffectType);
  }

  public static func StatusEffectSystem_ObjectHasStatusEffectWithTag(target: wref<GameObject>, tag: CName) -> Bool {
    return IsDefined(target) && VmScene.Effects().HasWithTag(target.GetEntityID(), tag);
  }
}

// A journal entry (JournalEntry is abstract): JournalManager.GetEntry finds
// one named "journal:<hash>".
public class VmJournalEntry extends JournalEntry {}

// A body that came (live.rs): what the scene's own makers give theirs.
public abstract class VmLive {
  // What the plugin asks the engine to do with a body (Red::CallVirtual).
  public static func Dispose(body: ref<Entity>) -> Void {
    TandemVmRemove(body);
  }

  public static func HideIrreversibly(body: ref<Entity>) -> Void {
    TandemVmRemove(body);
  }

  public static func Came(body: ref<Entity>, spec: ref<DynamicEntitySpec>) -> Void {
    let car = body as VmCar;
    if IsDefined(car) {
      car.vmRecord = spec.recordID;
    }
    let npc = body as VmNpc;
    if IsDefined(npc) {
      npc.vmRecord = spec.recordID;
      npc.vmAttitude = new VmAttitude();
      VmScene.Character(spec.recordID);
      npc.VmKeepBoard(npc.GetPuppetStateBlackboard());
      npc.VmBloodPool(true);
    }
    VmScene.Pools().Set(body.GetEntityID(), gamedataStatPoolType.Health, 100.0);
  }
}
