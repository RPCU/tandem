// Tests run outside the game by redscript-vm (tools/scripts-test.sh). This
// folder is compiled into a test bundle only, never into the game's.

// Test natives, implemented by the runner (shell/src/stubs.rs).
native func TandemVmAssert(cond: Bool, what: String) -> Void
native func TandemVmEqualStr(actual: String, expected: String, what: String) -> Void
native func TandemVmEqualInt(actual: Int32, expected: Int32, what: String) -> Void

// Natives with no Rust body, stubbed in script: VmStubs.<Class>_<Method>
// (static, same parameters) runs in place of Class.Method; per-test state
// through the runner's key/value natives.
native func TandemVmSetInt(key: String, value: Int32) -> Void
native func TandemVmGetInt(key: String) -> Int32
native func TandemVmSetStr(key: String, value: String) -> Void
native func TandemVmGetStr(key: String) -> String

public class VmStubs {
  public static func TandemNative_IsStarted() -> Bool {
    return TandemVmGetInt("started") != 0;
  }

  public static func TandemNative_Log(text: String) -> Void {
    TandemVmSetInt("logs", TandemVmGetInt("logs") + 1);
  }

  public static func TandemBossRules_Kind(chimera: Bool, cerberus: Bool, boss: Bool, maxtac: Bool) -> String {
    return s"\(chimera)/\(cerberus)/\(boss)/\(maxtac)";
  }

  // tandem/bosses.hpp's rule, stubbed: say what the script asked.
  public static func TandemBossRules_Mirrors(beingHacked: Bool, quickhack: Bool, daemon: Bool, interrupts: Bool, type: String) -> Bool {
    TandemVmSetStr("mirrors", s"\(beingHacked) \(quickhack) \(daemon) \(interrupts) \(type)");
    return true;
  }
}

// A fake of a native class: a script subclass whose methods stand in for the
// native ones (the VM calls a script override of a native method).
public class VmFakeEffect extends StatusEffect_Record {
  public let vmId: TweakDBID;
  public let vmTags: array<CName>;
  public let vmType: ref<VmFakeEffectType>;

  public func GetID() -> TweakDBID {
    return this.vmId;
  }

  public func GameplayTagsContains(tag: CName) -> Bool {
    return ArrayContains(this.vmTags, tag);
  }

  public func StatusEffectType() -> wref<StatusEffectType_Record> {
    return this.vmType;
  }
}

public class VmFakeEffectType extends StatusEffectType_Record {
  public let vmType: gamedataStatusEffectType;

  public func Type() -> gamedataStatusEffectType {
    return this.vmType;
  }
}

// A fake entity: what Kind reads of a puppet.
public class VmFakePuppet extends ScriptedPuppet {
  public let vmType: gamedataNPCType;
  public let vmRarity: gamedataNPCRarity;
  public let vmBoss: Bool;

  public func GetNPCType() -> gamedataNPCType {
    return this.vmType;
  }

  public func GetNPCRarity() -> gamedataNPCRarity {
    return this.vmRarity;
  }

  public func IsBoss() -> Bool {
    return this.vmBoss;
  }
}

// White-box access for the tests: what the tests add to our classes.
@addMethod(TandemBosses)
public func VmTestAdd(body: ref<TandemBossBody>) -> Void {
  ArrayPush(this.m_bodies, body);
}

@addMethod(TandemBosses)
public func VmTestFind(npc: Uint32) -> ref<TandemBossBody> {
  return this.Find(npc);
}

@addMethod(TandemBosses)
public func VmTestEarly() -> String {
  let out = "";
  let i = 0;
  while i < ArraySize(this.m_early) {
    out += s"\(i > 0 ? "," : "")\(this.m_early[i])@\(this.m_earlyHealth[i])";
    i += 1;
  }
  return out;
}

// The VM's semantics on what our code uses (a regression check of the VM).
public class TandemVmTestLanguage {
  private static func Fill(out values: array<Int32>, n: Int32) -> Bool {
    let i = 0;
    while i < n {
      ArrayPush(values, i * 10);
      i += 1;
    }
    return n > 0;
  }

  private static func Bump(event: TandemFightEvent) -> Float {
    event.damage += 1.0;
    return event.damage;
  }

  public static func TestOutParam() -> Void {
    let values: array<Int32>;
    TandemVmAssert(TandemVmTestLanguage.Fill(values, 3), "filled");
    TandemVmEqualStr(TandemBosses.Ints(values), "0,10,20", "written through out");
  }

  public static func TestStructsAreValues() -> Void {
    let event: TandemFightEvent;
    event.damage = 5.0;
    let copy = event;
    copy.damage = 9.0;
    TandemVmAssert(event.damage == 5.0, "a copy on assignment");
    TandemVmAssert(TandemVmTestLanguage.Bump(event) == 6.0 && event.damage == 5.0, "a copy when passed");
    let events: array<TandemFightEvent>;
    ArrayResize(events, 2);
    events[1].npc = 4u;
    TandemVmEqualInt(Cast<Int32>(events[1].npc), 4, "an element's field, in place");
    TandemVmEqualInt(Cast<Int32>(events[0].npc), 0, "a resized slot holds a default struct");
  }

  public static func TestSwitchEnumString() -> Void {
    let type = gamedataNPCType.Cerberus;
    let out = "";
    switch type {
      case gamedataNPCType.Chimera:
        out = "chimera";
        break;
      case gamedataNPCType.Cerberus:
        out = "cerberus";
        break;
      default:
        out = "other";
    }
    TandemVmEqualStr(out, "cerberus", "switch on an enum");
    TandemVmEqualStr(s"\(type)", "Cerberus", "an enum interpolated");
    TandemVmEqualStr(EnumValueToString("gamedataNPCType", Cast<Int64>(EnumInt(type))), "Cerberus", "EnumValueToString");
    let name = n"Tandem.Puppet";
    TandemVmAssert(Equals(StringToName("Tandem." + "Puppet"), name), "a CName made at run time");
    TandemVmAssert(Equals(TDBID.Create("Items." + "Preset_Overture_Default"), t"Items.Preset_Overture_Default"), "a TweakDBID made at run time");
  }

  public static func TestShortCircuit() -> Void {
    let body: ref<TandemBossBody>;
    TandemVmAssert(!(IsDefined(body) && body.own), "&& stops at a null");
    body = new TandemBossBody();
    TandemVmAssert(!IsDefined(body) || !body.own, "|| reads the field");
    let base: ref<IScriptable> = body;
    TandemVmAssert(IsDefined(base as TandemBossBody), "as: the same class");
    TandemVmAssert(!IsDefined(base as TandemBosses), "as: another class");
  }
}

public class TandemVmTestBosses {
  public static func TestInts() -> Void {
    TandemVmEqualStr(TandemBosses.Ints([]), "none", "empty");
    TandemVmEqualStr(TandemBosses.Ints([7]), "7", "one");
    TandemVmEqualStr(TandemBosses.Ints([1, -2, 30]), "1,-2,30", "three");
  }

  // TweakDBID literals, ==, &&, ||, !, ArrayContains, an array returned.
  public static func TestBreachRunnable() -> Void {
    let programs: array<TweakDBID> = [t"MinigameAction.NetworkTurretShutdown", t"MinigameAction.NetworkLootShard", t"MinigameAction.VulnerabilityMinigame"];
    let runnable = TandemBreach.Runnable(programs);
    TandemVmEqualStr(TandemBosses.Names(runnable), "MinigameAction.NetworkTurretShutdown MinigameAction.VulnerabilityMinigame", "no loot");
    ArrayPush(programs, t"MinigameAction.NetworkTurretFriendly");
    runnable = TandemBreach.Runnable(programs);
    TandemVmEqualStr(TandemBosses.Names(runnable), "MinigameAction.VulnerabilityMinigame MinigameAction.NetworkTurretFriendly", "friendly wins over shutdown");
    TandemVmEqualInt(ArraySize(programs), 4, "the caller's array untouched");
  }

  // Value semantics: an array assigned or passed is a copy.
  public static func TestArraysAreValues() -> Void {
    let a: array<Int32> = [1, 2];
    let b = a;
    ArrayPush(b, 3);
    TandemVmEqualInt(ArraySize(a), 2, "a copy on assignment");
    TandemVmEqualStr(TandemBosses.Ints(b), "1,2,3", "the copy grew");
  }

  // A native static of the game's (TDBID.ToStringDEBUG), stubbed in Rust.
  public static func TestNames() -> Void {
    TandemVmEqualStr(TandemBosses.Names([]), "none", "empty");
    TandemVmEqualStr(TandemBosses.Names([t"BaseStatusEffect.Stun", t"BaseStatusEffect.Blind"]),
      "BaseStatusEffect.Stun BaseStatusEffect.Blind", "two records");
  }

  // A script class instance: fields set, a method on another instance.
  public static func TestSpotTaken() -> Void {
    let bosses = new TandemBosses();
    let body = new TandemBossBody();
    body.npc = 42u;
    body.own = true;
    bosses.VmTestAdd(body);
    let other = new TandemBossBody();
    other.npc = 43u;
    other.own = false;
    bosses.VmTestAdd(other);
    bosses.SpotTaken(42u, 7u);
    bosses.SpotTaken(43u, 8u);
    TandemVmAssert(Equals(bosses.VmTestFind(42u).spotBy, 7u), "our boss: the player who took its spot");
    TandemVmAssert(Equals(other.spotBy, 0u), "a proxy: not ours to count");
    TandemVmAssert(!IsDefined(bosses.VmTestFind(44u)), "no such boss");
  }

  // A native struct, ArrayFindFirst's index, and a word kept for later.
  public static func TestTakeEarly() -> Void {
    let bosses = new TandemBosses();
    let event: TandemFightEvent;
    event.kind = 16;
    event.npc = 9u;
    event.damage = 50.0;
    bosses.Take(event, null);
    event.npc = 9u;
    event.damage = 40.0;
    bosses.Take(event, null);
    event.npc = 11u;
    bosses.Take(event, null);
    TandemVmEqualStr(bosses.VmTestEarly(), "9@40,11@40", "early words, one per NPC, the last health");
  }

  // Native records faked by script subclasses; vanilla script code
  // (TandemBreach.IsDaemonEffect, TandemHacks.Interrupts) runs for real;
  // a core rule (TandemBossRules.Mirrors) stubbed in script.
  public static func TestMirrorsAsks() -> Void {
    TandemVmAssert(!TandemBosses.Mirrors(null), "no record");
    let type = new VmFakeEffectType();
    type.vmType = gamedataStatusEffectType.Burning;
    let effect = new VmFakeEffect();
    effect.vmId = t"AIQuickHackStatusEffect.BeingHacked";
    effect.vmTags = [n"Quickhack", n"Debuff"];
    effect.vmType = type;
    TandemVmAssert(TandemBosses.Mirrors(effect), "the rule's answer");
    TandemVmEqualStr(TandemVmGetStr("mirrors"), "true true false false Burning", "being hacked, a quickhack, burning");

    let daemon = new VmFakeEffect();
    daemon.vmId = t"MinigameAction.VulnerabilityMinigame";
    TandemBosses.Mirrors(daemon);
    TandemVmEqualStr(TandemVmGetStr("mirrors"), "false false true false Misc", "a daemon, no type: Misc");

    let malfunction = new VmFakeEffect();
    malfunction.vmId = t"BaseStatusEffect.Something";
    malfunction.vmTags = [n"CyberwareMalfunction"];
    TandemBosses.Mirrors(malfunction);
    TandemVmEqualStr(TandemVmGetStr("mirrors"), "false false false true Misc", "interrupts an upload");
  }

  // A fake puppet (a script subclass of the game's ScriptedPuppet).
  public static func TestKindAsks() -> Void {
    TandemVmEqualStr(TandemBosses.Kind(null), "", "no puppet");
    let npc = new VmFakePuppet();
    npc.vmType = gamedataNPCType.Cerberus;
    npc.vmRarity = gamedataNPCRarity.MaxTac;
    TandemVmEqualStr(TandemBosses.Kind(npc), "false/true/false/true", "a Cerberus, MaxTac");
    npc.vmType = gamedataNPCType.Human;
    npc.vmRarity = gamedataNPCRarity.Boss;
    npc.vmBoss = true;
    TandemVmEqualStr(TandemBosses.Kind(npc), "false/false/true/false", "a boss");
  }

  // A static native of ours (TandemNative.IsStarted), stubbed in Rust.
  public static func TestHeardNotStarted() -> Void {
    TandemBosses.Heard(null, null);
    TandemVmAssert(!TandemNative.IsStarted(), "the stub says not started");
    TandemVmSetInt("started", 1);
    TandemVmAssert(TandemNative.IsStarted(), "the stub says started");
  }
}
