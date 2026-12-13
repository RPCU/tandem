// The scripts' decisions on records outside the game: what they pass to
// core's rules (TandemRecords.Kinds, core/src/records.cpp) and do with the
// answer, never a record's name (docs/architecture/mod-compat.md, "Record
// names": TDBID.ToStringDEBUG is empty on a clean install).

// records::KindsOf as core answers it for the records these tests name: a
// part's word in a record the game names, or in one of the tags it tests.
// (The VM's TweakDBID is its name: the stub reads it; the scripts never
// do.)
public abstract class VmStubsRecords {
  public static func TandemRecords_Kinds(id: TweakDBID, tags: array<CName>) -> Int32 {
    TandemVmSetStr("kinds", TDBID.ToStringDEBUG(id));
    let words = ["NoMovement", "NoCameraControl", "ForceCrouch", "BodyCarrying", "PhoneCall", "Braindance", "FastForward", "FocusModeLocomotion", "DriverCombat", "VehicleCombat", "SecurityLocker", "FistFight", "ShootingRange", "BlockAllHubMenu", "BlockAllMenu", "BlockFastTravel", "InfiniteAmmo", "NoPhone", "PhoneInterrupted", "NoCombat", "NoWeapons", "Fists", "Melee", "Johnny", "SoMi", "Songbird", "BaseStatusEffect.Crippled", "BaseStatusEffect.Dismembered", "Silverhand", "NoDriving", "VehicleBlockExit", "VehicleNoInteraction", "VehicleOnlyForward", "VehicleScene", "VehicleFPP", "VehicleNoSummoning", "MetroRide"];
    let bits = [1, 1, 1, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 4, 4, 8, 8, 8, 8, 16, 16, 16, 32, 32, 64, 128, 128, 128, 128, 128, 128, 128, 128];
    let name = TDBID.ToStringDEBUG(id);
    let kinds = 0;
    let i = 0;
    while i < ArraySize(words) {
      let held = StrContains(name, words[i]);
      for tag in tags {
        if StrContains(NameToString(tag), words[i]) {
          held = true;
        }
      }
      if held {
        kinds = kinds | bits[i];
      }
      i += 1;
    }
    return kinds;
  }

  // Our table (core/src/record_names.inc) holds every name these tests use.
  public static func TandemRecords_Name(id: TweakDBID) -> String {
    return TDBID.ToStringDEBUG(id);
  }

  public static func TandemRecords_Hash(id: TweakDBID) -> String {
    return "<TDBID:00000000:00>";
  }

  public static func TandemBossRules_PhaseOf(effects: array<TweakDBID>) -> Int32 {
    let phase = 0;
    for id in effects {
      if id == t"AdamSmasher.Phase2" {
        phase = Max(phase, 2);
      } else if id == t"AdamSmasher.Phase1" {
        phase = Max(phase, 1);
      }
    }
    return phase;
  }
}

public class TandemVmTestRecords {
  private static func Restriction(id: TweakDBID, tags: array<CName>) -> ref<VmEffectRecord> {
    ArrayPush(tags, n"GameplayRestriction");
    return VmScene.Record(id, gamedataStatusEffectType.Misc, tags);
  }

  // A restriction is told by its id and its tags: shared, a mode, the V's
  // own activity.
  public static func TestRestrictionsByRecord() -> Void {
    VmScene.Reset();
    let still = TandemVmTestRecords.Restriction(t"GameplayRestriction.NoMovement", []);
    TandemVmAssert(!TandemRestrictions.IsShared(still), "the body held: not shared");
    TandemVmAssert(TandemSpectate.IsMode(still), "the body held: the story's mode");
    TandemVmEqualStr(TandemVmGetStr("kinds"), "GameplayRestriction.NoMovement", "asked of core by its id");
    let jump = TandemVmTestRecords.Restriction(t"GameplayRestriction.NoJump", []);
    TandemVmAssert(TandemRestrictions.IsShared(jump), "a rule on the place: shared");
    TandemVmAssert(!TandemSpectate.IsMode(jump), "not a mode");
    TandemVmAssert(TandemSpectate.Restricts(jump), "a moment's restriction");
    // A quest's own record, its tag the activity.
    let carried = TandemVmTestRecords.Restriction(t"GameplayRestriction.q105_Carry", [n"BodyCarryingGeneric"]);
    TandemVmAssert(!TandemRestrictions.IsShared(carried), "a body carried: our V's own");
    TandemVmAssert(!TandemSpectate.IsMode(carried), "nor a mode");
    let camera = TandemVmTestRecords.Restriction(t"GameplayRestriction.NoCameraControl", [n"CameraAnimation"]);
    TandemVmAssert(!TandemSpectate.IsMode(camera), "a camera animation is IsCamera's");
    TandemVmAssert(TandemSpectate.IsCamera(camera), "it is");
    let plain = VmScene.Record(t"BaseStatusEffect.Stun", gamedataStatusEffectType.Stunned, []);
    TandemVmAssert(!TandemRestrictions.IsShared(plain), "no restriction");
    // The host's seat in its quest's ride, by the tags: its moment, never
    // worn by a guest (one following in its own car could not drive it).
    let wheel = TandemVmTestRecords.Restriction(t"GameplayRestriction.q103_Ride", [n"NoDriving"]);
    TandemVmAssert(TandemRestrictions.IsRide(wheel), "no driving: the host's seat");
    TandemVmAssert(!TandemRestrictions.IsShared(wheel), "not shared");
    TandemVmAssert(TandemSpectate.Restricts(wheel), "still a moment");
    TandemVmAssert(!TandemSpectate.IsMode(wheel), "no body mode");
    let seat = TandemVmTestRecords.Restriction(t"GameplayRestriction.q103_Seat", [n"VehicleScene", n"VehicleFPP", n"NoWeaponWheel"]);
    TandemVmAssert(TandemRestrictions.IsRide(seat) && !TandemRestrictions.IsShared(seat), "a scene's seat: the host's");
    TandemVmAssert(!TandemRestrictions.IsRide(jump), "a rule on the place is no seat");
    let chase = TandemVmTestRecords.Restriction(t"GameplayRestriction.q103_Chase", [n"VehicleCombat", n"VehicleBlockExit"]);
    TandemVmAssert(!TandemRestrictions.IsRide(chase) && !TandemRestrictions.IsShared(chase), "driving in combat stays our V's own activity");
  }

  // The phone kept away alone and weapons away.
  public static func TestPhoneAndWeapons() -> Void {
    VmScene.Reset();
    let phone = TandemVmTestRecords.Restriction(t"GameplayRestriction.NoPhone", []);
    TandemVmAssert(TandemRestrictions.PhoneOnly(phone), "NoPhone by its id");
    TandemVmAssert(!TandemSpectate.Restricts(phone), "no moment by itself");
    let interrupted = TandemVmTestRecords.Restriction(t"GameplayRestriction.q000_Quiet", [n"PhoneInterrupted"]);
    TandemVmAssert(TandemRestrictions.PhoneOnly(interrupted), "PhoneInterrupted by its tag");
    TandemVmTestRecords.Restriction(t"GameplayRestriction.NoWeapons", []);
    TandemVmAssert(TandemRestrictions.KeepsWeaponsAway(t"GameplayRestriction.NoWeapons"), "NoWeapons by its id");
    TandemVmTestRecords.Restriction(t"GameplayRestriction.ClubRule", [n"Fists"]);
    TandemVmAssert(TandemRestrictions.KeepsWeaponsAway(t"GameplayRestriction.ClubRule"), "fists only by the tag");
    TandemVmAssert(!TandemRestrictions.KeepsWeaponsAway(t"GameplayRestriction.Unknown"), "no record: nothing away");
  }

  // The story's look and a limb.
  public static func TestStoryEffectsAndLimbs() -> Void {
    VmScene.Reset();
    let sick = VmScene.Record(t"BaseStatusEffect.JohnnySicknessLow", gamedataStatusEffectType.Misc, []);
    TandemVmAssert(TandemStorySystem.IsStoryEffect(sick), "Johnny's relic by its id");
    let mark = VmScene.Record(t"BaseStatusEffect.q306_Mark", gamedataStatusEffectType.Misc, [n"JohnnySickness"]);
    TandemVmAssert(TandemStorySystem.IsStoryEffect(mark), "or its tag");
    let stun = VmScene.Record(t"BaseStatusEffect.Stun", gamedataStatusEffectType.Stunned, []);
    TandemVmAssert(!TandemStorySystem.IsStoryEffect(stun), "a stun is not the story's");
    let leg = VmScene.Record(t"BaseStatusEffect.DismemberedLegLeft", gamedataStatusEffectType.Misc, []);
    TandemVmAssert(TandemOutcomes.IsLimbEffect(leg), "a limb by its id");
    TandemVmAssert(!TandemOutcomes.IsLimbEffect(stun), "a stun is no limb");
  }

  // A log's name: our table's, "none" for no record.
  public static func TestNames() -> Void {
    TandemVmEqualStr(TandemNames.Of(t"Attacks.FragGrenade"), "Attacks.FragGrenade", "our table's");
    TandemVmEqualStr(TandemNames.Of(TDBID.None()), "none", "no record");
  }

  // A boss's phase from its effects' ids.
  public static func TestBossPhaseByIds() -> Void {
    VmScene.Reset();
    let boss = VmScene.Npc(1001ul, t"Character.main_boss_adam_smasher", new Vector4(0.0, 10.0, 0.0, 1.0));
    let phase = VmScene.Record(t"AdamSmasher.Phase2", gamedataStatusEffectType.Misc, []);
    let burning = VmScene.Record(t"BaseStatusEffect.Burning", gamedataStatusEffectType.Burning, []);
    VmScene.Effects().Add(boss.GetEntityID(), phase, EntityID.FromHash(0ul));
    VmScene.Effects().Add(boss.GetEntityID(), burning, EntityID.FromHash(0ul));
    TandemVmEqualInt(TandemBosses.Phase(boss), 2, "its phase effect's id");
  }
}
