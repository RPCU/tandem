// scripts/tandem/Shots.reds outside the game: a proxy's own shots are
// dropped at AIWeapon.Fire, and the `shot rounds` state holds once its own
// ranged hits reach our V all the same (TandemShots.OwnHitsUnseenBy;
// combat.md §13.230). And which of our NPCs' shots at a partner's puppet may
// land (TandemShouldHitAsPlayer), which leaves the puppet's component as it
// is: several NPCs fire at it at once (re.md §13.463).

public class TandemVmTestShots {
  // Fewer than OwnHitsUnseen() own hits: no state; that many or more: held.
  public static func TestOwnHitsUnseen() -> Void {
    TandemVmAssert(!TandemShots.OwnHitsUnseenBy(0), "none: no state");
    TandemVmAssert(!TandemShots.OwnHitsUnseenBy(TandemShots.OwnHitsUnseen() - 1), "fewer: no state");
    TandemVmAssert(TandemShots.OwnHitsUnseenBy(TandemShots.OwnHitsUnseen()), "that many: the state");
    TandemVmAssert(TandemShots.OwnHitsUnseenBy(40), "more: the state");
  }

  // Smasher's missiles (boss-late-join 2026-12-26: the last fired at 33.1 s,
  // blasts to 36.6 s): on the V's game each blast is its shot's, on its
  // owner's left to that game; a plain shot's 3 s stay, and another shooter
  // or another player has none of it.
  public static func TestMissilesInFlight() -> Void {
    VmScene.Reset();
    let boss = TandemVmTestShots.Body(71ul);
    let ganger = TandemVmTestShots.Body(72ul);
    let v = TandemVmTestShots.Body(73ul);
    let third = TandemVmTestShots.Body(74ul);
    let system = VmTandemSystem.Register();
    system.m_puppets = [];
    TandemVmTestShots.Puppet(system, 2u, 73ul);
    TandemVmTestShots.Puppet(system, 3u, 74ul);
    let shots = new TandemShots();
    shots.Start(GetGameInstance());
    let atV = TandemVmTestShots.Blast(boss, v);
    // The boss's plain shot after its last missile leaves the missile's time.
    shots.NoteRecent(EntityID.FromHash(71ul), 33.1, true);
    shots.NoteRecent(EntityID.FromHash(71ul), 33.2, false);
    shots.NoteRecent(EntityID.FromHash(72ul), 33.1, false);
    shots.NoteAnnounced(EntityID.FromHash(71ul), 2u, 33.1, true);
    shots.NoteAnnounced(EntityID.FromHash(71ul), 2u, 33.2, false);
    shots.NoteAnnounced(EntityID.FromHash(72ul), 2u, 33.1, false);
    TandemVmSetTime(36.0);
    TandemVmAssert(shots.IsSimulatedHit(TandemVmTestShots.Blast(ganger, v)), "a plain shot's hit within 3 s");
    TandemVmSetTime(36.6);
    TandemVmAssert(shots.IsSimulatedHit(atV), "a missile's blast 3.5 s on is the shot's, no proxy's own");
    TandemVmAssert(shots.SimulatedByGuest(atV), "and the owner's own copy of it is left to that V's game");
    TandemVmAssert(shots.HandedAway(atV) && !shots.HandedAway(TandemVmTestShots.Blast(ganger, v)), "so is its blast on that V's car");
    TandemVmAssert(!shots.IsSimulatedHit(TandemVmTestShots.Blast(ganger, v)), "a plain shot's 3 s are over");
    TandemVmAssert(!shots.SimulatedByGuest(TandemVmTestShots.Blast(ganger, v)), "on both games");
    TandemVmAssert(!shots.SimulatedByGuest(TandemVmTestShots.Blast(boss, third)), "the blast that caught a third V is the owner's");
    let beam = TandemVmTestShots.Blast(boss, v);
    (beam.attackData.GetAttackDefinition() as VmAttack).vmRecord = new VmAttackRecord();
    TandemVmAssert(!shots.IsSimulatedHit(beam) && !shots.SimulatedByGuest(beam), "a hit that is no blast is no missile's");
    TandemVmSetTime(44.0);
    TandemVmAssert(!shots.IsSimulatedHit(atV) && !shots.SimulatedByGuest(atV), "no missile flies 10 s");
  }

  private static func Body(id: Uint64) -> ref<GameObject> {
    let body = new VmShotAt();
    TandemVmPlace(body, EntityID.FromHash(id), Vector4(0.0, 0.0, 0.0, 1.0), 0.0);
    return body;
  }

  private static func Puppet(system: ref<TandemSystem>, player: Uint32, id: Uint64) -> Void {
    let puppet = new TandemPuppet();
    puppet.player = player;
    puppet.id = EntityID.FromHash(id);
    ArrayPush(system.m_puppets, puppet);
  }

  private static func Blast(by: ref<GameObject>, target: ref<GameObject>) -> ref<gameHitEvent> {
    let hit = new gameHitEvent();
    hit.target = target;
    hit.attackData = new AttackData();
    hit.attackData.SetInstigator(by);
    hit.attackData.SetAttackType(gamedataAttackType.Ranged);
    let definition = new VmAttack();
    definition.vmRecord = new VmBlastRecord();
    hit.attackData.SetAttackDefinition(definition);
    return hit;
  }

  // Two shooters, a smart gun's and another's, at one puppet behind cover:
  // each shot by its own gun's cover rule, none before the time between
  // hits, and nothing of theirs kept in the puppet's component.
  public static func TestShotsAtPuppet() -> Void {
    VmScene.Reset();
    TandemVmSet("GetStatsSystem", new VmOnes());
    let smart = TandemVmTestShots.Shooter(71ul, t"Items.Preset_Vm_Smart", gamedataWeaponEvolution.Smart);
    let plain = TandemVmTestShots.Shooter(72ul, t"Items.Preset_Vm_Plain", gamedataWeaponEvolution.Power);
    let puppet = new VmShotAt();
    TandemVmPlace(puppet, EntityID.FromHash(73ul), Vector4(0.0, 0.0, 0.0, 1.0), 0.0);
    let component = new VmTargetShoot();
    component.vmObject = puppet;
    TandemVmSetTime(100.0);
    TandemVmTestShots.Expect(component, smart, true, 0.5, "a smart gun's first shot");
    TandemVmTestShots.Expect(component, plain, false, 0.25, "another gun's at the same time");
    TandemVmSetTime(100.3);
    TandemVmTestShots.Expect(component, smart, false, 0.5, "the smart gun's, 0.3 s on");
    TandemVmTestShots.Expect(component, plain, true, 0.25, "the other's, 0.3 s on");
    TandemVmSetTime(100.9);
    TandemVmTestShots.Expect(component, smart, true, 0.5, "the smart gun's, 0.6 s after the last hit");
    TandemVmEqualInt(component.vmHitters, 3, "each shot that lands makes a recent hitter");
    TandemVmAssert(!IsDefined(component.m_weaponRecord), "no gun's record kept in the puppet's component");
  }

  private static func Shooter(id: Uint64, gun: TweakDBID, evolution: gamedataWeaponEvolution) -> ref<VmShotAt> {
    let shooter = new VmShotAt();
    TandemVmPlace(shooter, EntityID.FromHash(id), Vector4(5.0, 0.0, 0.0, 1.0), 0.0);
    shooter.VmSource(new VmSourceShoot());
    let record = new VmGunRecord();
    record.vmEvolution = new VmEvolution();
    record.vmEvolution.vmType = evolution;
    TandemVmSet("record:" + TDBID.ToStringDEBUG(gun), record);
    let weapon = new WeaponObject();
    TandemVmSetNative(weapon, "item", ToVariant(ItemID.FromTDBID(gun)));
    shooter.vmGun = weapon;
    return shooter;
  }

  private static func Expect(component: ref<VmTargetShoot>, shooter: ref<VmShotAt>, lands: Bool, cover: Float, what: String) -> Void {
    let group = 0.0;
    let got = 0.0;
    let why = -1;
    let landed = component.TandemShouldHitAsPlayer(shooter, shooter.vmGun, 1.0, shooter, 2u, group, got, why);
    TandemVmAssert(Equals(landed, lands), s"\(what): \(lands ? "lands" : "aimed to miss")");
    TandemVmAssert(AbsF(got - cover) < 0.001, s"\(what): cover \(got), its own gun's \(cover)");
    TandemVmEqualInt(why, 0, s"\(what): no gate");
  }
}

// A missile's blast.
public class VmBlastRecord extends Attack_GameEffect_Record {
  public func EffectName() -> CName {
    return n"royce_explosions";
  }
}

// Every stat 1.
public class VmOnes extends StatsSystem {
  public func GetStatValue(objID: StatsObjectID, type: gamedataStatType) -> Float {
    return 1.0;
  }
}

// A shooter or its target: a body that is no NPC (no senses, no wall gate).
public class VmShotAt extends GameObject {
  public let vmGun: ref<WeaponObject>;
}

@addMethod(GameObject)
public func VmSource(source: ref<SourceShootComponent>) -> Void {
  this.m_sourceShootComponent = source;
}

public class VmSourceShoot extends SourceShootComponent {
  public func GetContinuousLineOfSightToTarget(target: ref<GameObject>, out continuousLineOfSight: Float) -> Bool {
    continuousLineOfSight = 5.0;
    return true;
  }

  public func CanSeeSecondaryPointOfTarget(target: ref<GameObject>) -> Bool {
    return false;
  }

  public func GetLineOfSightTBHModifier(target: ref<GameObject>) -> Float {
    return 1.0;
  }
}

public class VmTargetShoot extends TargetShootComponent {
  public let vmObject: ref<GameObject>;
  public let vmHitters: Int32;

  public func GetGameObject() -> ref<GameObject> {
    return this.vmObject;
  }

  public func GetPackageName() -> String {
    return "Vm";
  }

  public func GetDistanceCoefficient(weapon: wref<WeaponObject>, targetPosition: Vector4) -> Float {
    return 1.0;
  }

  public func GetGroupCoefficient(weaponOwner: ref<GameObject>) -> Float {
    return 1.0;
  }

  public func TandemVisibilityOf(weapon: ref<WeaponObject>, sight: Float) -> Float {
    return sight > 0.0 ? 1.0 : 0.0;
  }

  public func InsertRecentHitter(weaponOwner: wref<GameObject>) -> Void {
    this.vmHitters += 1;
  }
}

public class VmGunRecord extends WeaponItem_Record {
  public let vmEvolution: ref<VmEvolution>;

  public func Evolution() -> wref<WeaponEvolution_Record> {
    return this.vmEvolution;
  }

  public func ItemType() -> wref<ItemType_Record> {
    return new VmGunType();
  }
}

public class VmGunType extends ItemType_Record {
  public func Type() -> gamedataItemType {
    return gamedataItemType.Wea_Handgun;
  }
}

public class VmEvolution extends WeaponEvolution_Record {
  public let vmType: gamedataWeaponEvolution;

  public func Type() -> gamedataWeaponEvolution {
    return this.vmType;
  }
}

public class VmStubsShots {
  // The engine's own line of sight, as it reads one here.
  public static func TandemCombatRules_PuppetLineOfSight(engineRead: Bool, engineValue: Float, seen: Bool, since: Float, last: Float, now: Float, cooldown: Float, minimum: Float, rate: Float) -> Float {
    return engineRead ? engineValue : 0.0;
  }
}
