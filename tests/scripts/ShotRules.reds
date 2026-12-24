// A shot at a V or a puppet in a session (scripts/tandem/Shots.reds, our
// HandleBeingShot and HandleMissed): the same outcome as the game's own
// methods, run beside ours on the same shot, and nothing written into the
// target's component, where several NPCs' shots would write at once (research
// re.md §13.463). In a living world: the game's own methods call on the
// record a shooter without a gun has not, which the game skips.

public class TandemVmTestLiveShotRules {
  // Every gun, shooter, target, sight and time since the last hit: the game's
  // answer (no session: its methods run) and ours (a session) are the same.
  public static func TestAsTheGameDecides() -> Void {
    VmScene.Reset();
    TandemVmSet("GetStatsSystem", new VmAccuracy());
    TandemVmSet("GetTransactionSystem", new VmPlainItems());
    let guns = TandemVmTestLiveShotRules.Guns();
    let shooters = TandemVmTestLiveShotRules.Shooters();
    let targets: array<ref<GameObject>>;
    ArrayPush(targets, VmScene.Player(801ul, Vector4(0.0, 0.0, 0.0, 1.0)));
    ArrayPush(targets, VmScene.Npc(802ul, t"Character.VmTarget", Vector4(0.0, 0.0, 0.0, 1.0)));
    let since: array<Float> = [0.0, 0.3, 0.8, 2.0, 50.0];
    let sights: array<Float> = [0.0, 1.0];
    let hits = 0;
    let misses = 0;
    let raised = 0;
    let low = 0;
    for gun in guns {
      for shooter in shooters {
        for target in targets {
          for sight in sights {
            for seconds in since {
              let game = TandemVmTestLiveShotRules.Shot(false, true, gun, shooter, target, sight, seconds);
              let ours = TandemVmTestLiveShotRules.Shot(true, true, gun, shooter, target, sight, seconds);
              TandemVmEqualStr(ours.Said(), game.Said(), s"\(TandemVmTestLiveShotRules.What(gun, shooter, target)), sight \(sight), \(seconds) s after the last hit");
              hits += game.vmMiss ? 0 : 1;
              misses += game.vmMiss ? 1 : 0;
              raised += game.vmMiss && game.vmRaised ? 1 : 0;
              low += game.vmMiss && game.vmLow ? 1 : 0;
            }
          }
        }
      }
    }
    TandemVmAssert(hits > 20 && misses > 20 && raised > 5 && low > 5, s"hits, misses, raised ones and ones out of low cover among them (\(hits), \(misses), \(raised), \(low))");
  }

  // The time between hits switched off for this target: straight at it, and
  // the caller's `miss` as it was.
  public static func TestSwitchedOff() -> Void {
    VmScene.Reset();
    TandemVmSet("GetStatsSystem", new VmAccuracy());
    TandemVmSet("GetTransactionSystem", new VmPlainItems());
    let guns = TandemVmTestLiveShotRules.Guns();
    let shooters = TandemVmTestLiveShotRules.Shooters();
    let target = VmScene.Player(801ul, Vector4(0.0, 0.0, 0.0, 1.0));
    for before in [true, false] {
      TandemVmSetInt("missBefore", before ? 1 : 0);
      let game = TandemVmTestLiveShotRules.Shot(false, false, guns[0], shooters[0], target, 1.0, 0.0);
      let ours = TandemVmTestLiveShotRules.Shot(true, false, guns[0], shooters[0], target, 1.0, 0.0);
      TandemVmEqualStr(ours.Said(), game.Said(), "switched off");
      TandemVmAssert(Equals(ours.vmMiss, before), "the caller's miss untouched");
    }
    TandemVmSetInt("missBefore", 0);
  }

  // The component's records and their ids stay as they were, whoever shoots;
  // the game's own methods write all four, so this can fail.
  public static func TestNothingWrittenIntoTheTarget() -> Void {
    VmScene.Reset();
    TandemVmSet("GetStatsSystem", new VmAccuracy());
    TandemVmSet("GetTransactionSystem", new VmPlainItems());
    let target = VmScene.Player(801ul, Vector4(0.0, 0.0, 0.0, 1.0));
    let guns = TandemVmTestLiveShotRules.Guns();
    let shooters = TandemVmTestLiveShotRules.Shooters();
    let gunBefore = new VmGunRecord();
    let kindBefore = new VmCharacterRecord();
    for session in [true, false] {
      for landing in [true, false] {
        let component = new VmAimedAt();
        component.vmOn = true;
        component.vmObject = target;
        component.m_weaponRecord = gunBefore;
        component.m_weaponTDBID = t"Items.Preset_Vm_Before";
        component.m_characterRecord = kindBefore;
        component.m_characterTDBID = t"Character.VmBefore";
        TandemVmSetInt("started", session ? 1 : 0);
        TandemVmSetTime(100.0);
        component.vmLastHit = landing ? 0.0 : 100.0;
        let miss = false;
        component.HandleBeingShot(shooters[0], guns[0], Vector4(0.0, 0.0, 1.5, 1.0), 2.0, 1.0, miss);
        TandemVmAssert(NotEquals(miss, landing), "as meant: it lands or not");
        let gunKept = component.m_weaponRecord == gunBefore && component.m_weaponTDBID == t"Items.Preset_Vm_Before";
        let kindKept = component.m_characterRecord == kindBefore && component.m_characterTDBID == t"Character.VmBefore";
        if session {
          TandemVmAssert(gunKept, "a session: the gun's record and id left alone");
          TandemVmAssert(kindKept, "a session: the shooter's record and id left alone");
        } else {
          TandemVmAssert(!gunKept, "no session: the game keeps the gun's (its own method ran)");
          TandemVmAssert(Equals(kindKept, landing), "no session: the game keeps a missing shooter's");
        }
      }
    }
    TandemVmSetInt("started", 0);
  }

  // One shot, by the game's methods or ours, on a component of its own.
  private static func Shot(session: Bool, on: Bool, gun: ref<WeaponObject>, shooter: ref<GameObject>, target: ref<GameObject>, sight: Float, since: Float) -> ref<VmAimedAt> {
    let component = new VmAimedAt();
    component.vmOn = on;
    component.vmObject = target;
    component.vmLastHit = 100.0 - since;
    component.vmMiss = TandemVmGetInt("missBefore") != 0;
    TandemVmSetInt("started", session ? 1 : 0);
    TandemVmSetTime(100.0);
    component.vmOffset = component.HandleBeingShot(shooter, gun, Vector4(1.0, 2.0, 1.5, 1.0), 2.0, sight, component.vmMiss);
    TandemVmSetInt("started", 0);
    return component;
  }

  private static func What(gun: ref<WeaponObject>, shooter: ref<GameObject>, target: ref<GameObject>) -> String {
    return s"\(TDBID.ToStringDEBUG(ItemID.GetTDBID(gun.GetItemID()))) of \(EntityID.ToDebugStringDecimal(shooter.GetEntityID())) at \(EntityID.ToDebugStringDecimal(target.GetEntityID()))";
  }

  // A handgun, a smart one, a machine gun, one whose misses are never raised,
  // and an item with no weapon's record (no gun).
  private static func Guns() -> array<ref<WeaponObject>> {
    let guns: array<ref<WeaponObject>>;
    ArrayPush(guns, TandemVmTestLiveShotRules.Gun(t"Items.Preset_Vm_Hand", gamedataItemType.Wea_Handgun, gamedataWeaponEvolution.Power, true));
    ArrayPush(guns, TandemVmTestLiveShotRules.Gun(t"Items.Preset_Vm_Smart", gamedataItemType.Wea_SubmachineGun, gamedataWeaponEvolution.Smart, true));
    ArrayPush(guns, TandemVmTestLiveShotRules.Gun(t"Items.Preset_Vm_Heavy", gamedataItemType.Wea_HeavyMachineGun, gamedataWeaponEvolution.Power, true));
    ArrayPush(guns, TandemVmTestLiveShotRules.Gun(t"Items.Preset_Vm_Flat", gamedataItemType.Wea_Shotgun, gamedataWeaponEvolution.Tech, false));
    let none = new WeaponObject();
    TandemVmSetNative(none, "item", ToVariant(ItemID.FromTDBID(t"Items.VmNoGun")));
    ArrayPush(guns, none);
    return guns;
  }

  private static func Gun(id: TweakDBID, type: gamedataItemType, evolution: gamedataWeaponEvolution, raises: Bool) -> ref<WeaponObject> {
    let record = new VmRuledGun();
    record.vmGunType = new VmRuledType();
    record.vmGunType.vmType = type;
    record.vmEvolution = new VmEvolution();
    record.vmEvolution.vmType = evolution;
    record.vmRaises = raises;
    TandemVmSet("record:" + TDBID.ToStringDEBUG(id), record);
    let weapon = new WeaponObject();
    TandemVmSetNative(weapon, "item", ToVariant(ItemID.FromTDBID(id)));
    return weapon;
  }

  // An NPC whose record raises its misses, the same in low cover, one whose
  // record does not, a shooter that is no NPC (a turret), and one with no source component.
  private static func Shooters() -> array<ref<GameObject>> {
    let shooters: array<ref<GameObject>>;
    let raising = new VmRuledKind();
    raising.vmRaises = true;
    raising.vmHeight = 0.7;
    TandemVmSet("record:Character.VmRaising", raising);
    let flat = new VmRuledKind();
    flat.vmHeight = 0.4;
    TandemVmSet("record:Character.VmFlat", flat);
    ArrayPush(shooters, TandemVmTestLiveShotRules.Npc(811ul, t"Character.VmRaising"));
    ArrayPush(shooters, TandemVmTestLiveShotRules.Npc(812ul, t"Character.VmFlat"));
    let low = TandemVmTestLiveShotRules.Npc(813ul, t"Character.VmRaising") as ScriptedPuppet;
    low.VmInCover(n"Low");
    ArrayPush(shooters, low);
    let turret = new VmShotAt();
    TandemVmPlace(turret, EntityID.FromHash(814ul), Vector4(5.0, 0.0, 0.0, 1.0), 0.0);
    turret.VmSource(new VmSourceShoot());
    ArrayPush(shooters, turret);
    // (No source component: the game lets every shot of its land.)
    let bare = new VmShotAt();
    TandemVmPlace(bare, EntityID.FromHash(815ul), Vector4(5.0, 0.0, 0.0, 1.0), 0.0);
    ArrayPush(shooters, bare);
    return shooters;
  }

  private static func Npc(id: Uint64, kind: TweakDBID) -> ref<GameObject> {
    let record = TandemVmGet("record:" + TDBID.ToStringDEBUG(kind));
    let npc = VmScene.Npc(id, kind, Vector4(5.0, 0.0, 0.0, 1.0));
    TandemVmSet("record:" + TDBID.ToStringDEBUG(kind), record);
    npc.VmSource(new VmSourceShoot());
    return npc;
  }
}

// Every stat 1.
public class VmAccuracy extends StatsSystem {
  public func GetStatValue(objID: StatsObjectID, type: gamedataStatType) -> Float {
    return 1.0;
  }
}

// No item with a stat of its own (none pierces walls).
public class VmPlainItems extends TransactionSystem {
  public func GetItemData(obj: ref<GameObject>, itemID: ItemID) -> wref<gameItemData> {
    return new VmPlainItem();
  }
}

public class VmPlainItem extends gameItemData {
  public func GetStatValueByType(type: gamedataStatType) -> Float {
    return 0.0;
  }
}

public class VmRuledType extends ItemType_Record {
  public let vmType: gamedataItemType;

  public func Type() -> gamedataItemType {
    return this.vmType;
  }
}

public class VmRuledGun extends WeaponItem_Record {
  public let vmGunType: ref<VmRuledType>;
  public let vmEvolution: ref<VmEvolution>;
  public let vmRaises: Bool;

  public func Evolution() -> wref<WeaponEvolution_Record> {
    return this.vmEvolution;
  }

  public func ItemType() -> wref<ItemType_Record> {
    return this.vmGunType;
  }

  public func UseForcedTBHZOffset() -> Bool {
    return this.vmRaises;
  }
}

public class VmRuledKind extends VmCharacterRecord {
  public let vmRaises: Bool;
  public let vmHeight: Float;

  public func UseForcedTBHZOffset() -> Bool {
    return this.vmRaises;
  }

  public func ForcedTBHZOffset() -> Float {
    return this.vmHeight;
  }
}

// A shooter in cover, its stance on its own cover blackboard.
@addMethod(ScriptedPuppet)
public func VmInCover(stance: CName) -> Void {
  let mind = new VmMind();
  mind.vmCover = IBlackboard.Create(GetAllBlackboardDefs().AICover);
  mind.vmCover.SetName(GetAllBlackboardDefs().AICover.currentCoverStance, stance);
  this.m_aiController = mind;
}

public class VmMind extends AIHumanComponent {
  public let vmCover: ref<IBlackboard>;

  public func GetCoverBlackboard() -> ref<IBlackboard> {
    return this.vmCover;
  }
}

// The target's component: the engine's natives, each saying what it was given.
public class VmAimedAt extends TargetShootComponent {
  public let vmObject: ref<GameObject>;
  public let vmOn: Bool;
  public let vmMiss: Bool;
  public let vmRaised: Bool;
  public let vmLow: Bool;
  public let vmOffset: Vector4;
  public let vmLastHit: Float;
  public let vmHitters: Int32;
  public let vmMissed: String;

  public func Said() -> String {
    return s"miss \(this.vmMiss) at \(this.vmOffset.X) \(this.vmOffset.Y) \(this.vmOffset.Z), last hit \(this.vmLastHit), hitters \(this.vmHitters), offset asked \(this.vmMissed)";
  }

  public func GetGameObject() -> ref<GameObject> {
    return this.vmObject;
  }

  public func GetPackageName() -> String {
    return "Vm";
  }

  public func IsTimeBetweenHitsEnabled() -> Bool {
    return this.vmOn;
  }

  public func IsDebugEnabled() -> Bool {
    return false;
  }

  public func SetLastHitTime(value: Float) -> Void {
    this.vmLastHit = value;
  }

  public func GetLastHitTime() -> Float {
    return this.vmLastHit;
  }

  public func InsertRecentHitter(weaponOwner: wref<GameObject>) -> Void {
    this.vmHitters += 1;
  }

  public func GetBasicGroupCoefficient(weaponOwner: wref<GameObject>) -> Float {
    return 2.0;
  }

  // One player in this world (IsMultiplayer has no answer outside the game).
  public func GetPlayersNumCoefficient(weaponOwner: ref<GameObject>) -> Float {
    return 1.0;
  }

  // Each curve another value, so each kind of gun has its own time.
  public func GetValueFromCurve(curveName: CName, lookupValue: Float) -> Float {
    return 0.5 + Cast<Float>(StrLen(NameToString(curveName))) * 0.01;
  }

  public func GetDistanceCoefficientFromCurve(curveName: CName, lookupValue: Float) -> Float {
    return 0.5 + Cast<Float>(StrLen(NameToString(curveName))) * 0.02;
  }

  public func GetVisibilityCoefficientFromCurve(curveName: CName, lookupValue: Float) -> Float {
    return 0.5 + Cast<Float>(StrLen(NameToString(curveName))) * 0.01;
  }

  public func CalculateMissOffset(weaponOwner: wref<GameObject>, weapon: wref<WeaponObject>, shootAtPointWS: Vector4, maxSpread: Float, useForcedMissZOffset: Bool, forcedMissZOffset: Float, isInLowCover: Bool) -> Vector4 {
    this.vmRaised = useForcedMissZOffset;
    this.vmLow = isInLowCover;
    this.vmMissed = s"\(shootAtPointWS.X) \(shootAtPointWS.Y) \(shootAtPointWS.Z) spread \(maxSpread) raised \(useForcedMissZOffset) by \(forcedMissZOffset) low \(isInLowCover)";
    return Vector4(maxSpread, forcedMissZOffset, useForcedMissZOffset ? 1.0 : 0.5, 0.0);
  }
}
