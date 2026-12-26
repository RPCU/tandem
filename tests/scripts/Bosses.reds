// scripts/tandem/Bosses.reds outside the game: what its glue passes to the
// rules (TandemBossRules, core/include/tandem/bosses.hpp) and does with their
// answers, in a fake world (World.reds).

// The rules, as core/src/bosses.cpp answers them (each records its call
// where a test reads it); TandemFight's natives record what was sent.
public abstract class VmStubsBosses {
  // story::MoveOverScreen, as core/src/story.cpp answers it (Screens.reds,
  // before a boss's scripted kill moves our V).
  public static func TandemStory_MoveOverScreen(menu: Bool, stopLeft: Bool, urgent: Bool, closing: Float) -> Int32 {
    if !menu {
      return stopLeft ? 3 : 0;
    }
    if !urgent {
      return 1;
    }
    if closing < 0.0 {
      return 2;
    }
    return closing < 3.0 ? 1 : 4;
  }
  public static func TandemBossRules_Kind(chimera: Bool, cerberus: Bool, boss: Bool, maxtac: Bool) -> String {
    if chimera {
      return "chimera";
    }
    if cerberus {
      return "cerberus";
    }
    if boss {
      return "boss";
    }
    return maxtac ? "maxtac" : "";
  }

  public static func TandemBossRules_Mirrors(beingHacked: Bool, quickhack: Bool, daemon: Bool, interrupts: Bool, type: String) -> Bool {
    TandemVmSetStr("mirrors", s"\(beingHacked) \(quickhack) \(daemon) \(interrupts) \(type)");
    if beingHacked || quickhack || daemon || interrupts {
      return false;
    }
    return !Equals(type, "Bleeding") && !Equals(type, "Burning") && !Equals(type, "Electrocuted") && !Equals(type, "Poisoned") && !Equals(type, "Kill") && !Equals(type, "SoftKill");
  }

  // kSayEvery = 2 s; 1 say it, 2 it changed.
  public static func TandemBossRules_SayState(effects: array<TweakDBID>, sentEffects: array<TweakDBID>, spots: array<Int32>, sentSpots: array<Int32>, now: Float, sentAt: Float) -> Int32 {
    let same = ArraySize(effects) == ArraySize(sentEffects) && ArraySize(spots) == ArraySize(sentSpots);
    for id in effects {
      if !ArrayContains(sentEffects, id) {
        same = false;
      }
    }
    let i = 0;
    while same && i < ArraySize(spots) {
      same = spots[i] == sentSpots[i];
      i += 1;
    }
    let say = !same || now - sentAt >= 2.0;
    return (say ? 1 : 0) + (same ? 0 : 2);
  }

  // kWearHealth = 0.015, kWearWait = 0.5 s.
  public static func TandemBossRules_WearReady(wordHealth: Float, health: Float, now: Float, pendingSince: Float) -> Bool {
    return !(wordHealth >= 0.0 && AbsF(health - wordHealth) > 0.015 && now - pendingSince < 0.5);
  }

  // 0 keep, 1 break, 2 lower.
  public static func TandemBossRules_SpotFor(said: Int32, here: Float, dead: Bool) -> Int32 {
    if said < 0 || dead {
      return 0;
    }
    if said == 0 {
      return 1;
    }
    return here > Cast<Float>(said) + 0.5 ? 2 : 0;
  }

  // kBarRange = 100 m.
  public static func TandemBossRules_BarWanted(fighting: Bool, distance: Float, hostile: Bool, hidden: Bool) -> Bool {
    return fighting && distance <= 100.0 && hostile && !hidden;
  }

  // 0 keep, 1 ask its bar, 2 end it (dead or gone: not alive).
  public static func TandemBossRules_BarFor(said: Bool, held: Bool, alive: Bool, fighting: Bool, distance: Float, hostile: Bool, hidden: Bool) -> Int32 {
    if !alive && held {
      return 2;
    }
    let wanted = alive && VmStubsBosses.TandemBossRules_BarWanted(fighting, distance, hostile, hidden);
    if Equals(wanted, said) {
      return 0;
    }
    return wanted ? 1 : 2;
  }

  public static func TandemBossRules_Hurt(last: Float, now: Float) -> Bool {
    return last >= 0.0 && now < last - 0.5;
  }

  // kNearFight = 60 m.
  public static func TandemBossRules_NearestFighting(fighting: array<Bool>, distances: array<Float>) -> Int32 {
    let best = -1;
    let bestAt = 60.0;
    let i = 0;
    while i < ArraySize(fighting) && i < ArraySize(distances) {
      if fighting[i] && distances[i] < bestAt {
        best = i;
        bestAt = distances[i];
      }
      i += 1;
    }
    return best;
  }

  public static func TandemBossRules_SpotCredit(by: Uint32, now: Float, at: Float) -> Bool {
    return by != 0u && now - at < 10.0;
  }

  public static func TandemFight_SendBossState(npc: Uint32, health: Float, effects: array<TweakDBID>, spots: array<Int32>) -> Void {
    TandemVmSetInt("sends", TandemVmGetInt("sends") + 1);
    TandemVmSetStr("sent", s"\(npc) \(FloatToStringPrec(health, 2)) \(TandemBosses.Names(effects)) \(TandemBosses.Ints(spots))");
  }

  public static func TandemFight_BossEffects(npc: Uint32) -> array<TweakDBID> {
    return (TandemVmGet("word") as VmBossWord).effects;
  }

  public static func TandemFight_BossSpots(npc: Uint32) -> array<Int32> {
    return (TandemVmGet("word") as VmBossWord).spots;
  }

  public static func TandemFight_ForgetBoss(npc: Uint32) -> Void {}

  public static func TandemDegraded_Fallback(id: String, reason: String) -> Void {
    TandemVmSetInt("fallbacks", TandemVmGetInt("fallbacks") + 1);
    TandemVmSetStr("fallback", id + ": " + reason);
  }
}

// An owner's word on its boss (TandemFight.BossEffects, BossSpots).
public class VmBossWord {
  public let effects: array<TweakDBID>;
  public let spots: array<Int32>;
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

@addMethod(TandemBosses)
public func VmTestNow(now: Float) -> Void {
  this.m_now = now;
}

@addMethod(TandemBosses)
public func VmTestOwner(body: ref<TandemBossBody>) -> Void {
  this.Owner(body);
}

@addMethod(TandemBosses)
public func VmTestWear(body: ref<TandemBossBody>) -> Void {
  this.Wear(body, null);
}

@addMethod(TandemBosses)
public func VmTestLateSpots(body: ref<TandemBossBody>) -> Void {
  this.LateSpots(body);
}

@addMethod(TandemBosses)
public func VmTestSample() -> Void {
  this.Sample();
}

public abstract class VmBosses {
  // A boss NPC in the scene and its body in a TandemBosses.
  public static func Body(bosses: ref<TandemBosses>, npc: ref<VmNpc>, id: Uint32, own: Bool) -> ref<TandemBossBody> {
    let body = new TandemBossBody();
    body.npc = id;
    body.id = npc.GetEntityID();
    body.own = own;
    body.kind = "boss";
    body.record = npc.GetRecordID();
    bosses.VmTestAdd(body);
    return body;
  }

  public static func Bosses() -> ref<TandemBosses> {
    let bosses = new TandemBosses();
    bosses.Start(GetGameInstance());
    return bosses;
  }

  public static func Notices(player: ref<VmPlayer>) -> String {
    let out = "";
    let queued = TandemVmQueued(player);
    for event in queued {
      let notice = event as BossCombatNotifier;
      if IsDefined(notice) {
        out += (StrLen(out) > 0 ? " " : "") + (notice.combatEnded ? "ended" : "shown");
      }
    }
    return StrLen(out) > 0 ? out : "none";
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

  // Mirrors passes the rule what the record says: being hacked (its id), a
  // quickhack (its tag), a daemon's (TandemBreach.IsDaemonEffect), what
  // interrupts an upload (TandemHacks.Interrupts), its type's name (Misc
  // when it has none); the rule's answer is Mirrors' own.
  public static func TestMirrorsAsks() -> Void {
    TandemVmAssert(!TandemBosses.Mirrors(null), "no record");
    let hacked = VmScene.Record(t"AIQuickHackStatusEffect.BeingHacked", gamedataStatusEffectType.Burning, [n"Quickhack", n"Debuff"]);
    TandemVmAssert(!TandemBosses.Mirrors(hacked), "being hacked: not mirrored");
    TandemVmEqualStr(TandemVmGetStr("mirrors"), "true true false false Burning", "being hacked, a quickhack, burning");

    let daemon = new VmEffectRecord();
    daemon.vmId = t"MinigameAction.VulnerabilityMinigame";
    TandemBosses.Mirrors(daemon);
    TandemVmEqualStr(TandemVmGetStr("mirrors"), "false false true false Misc", "a daemon, no type: Misc");

    let malfunction = VmScene.Record(t"BaseStatusEffect.Something", gamedataStatusEffectType.Misc, [n"CyberwareMalfunction"]);
    TandemBosses.Mirrors(malfunction);
    TandemVmEqualStr(TandemVmGetStr("mirrors"), "false false false true Misc", "interrupts an upload");

    let phase = VmScene.Record(t"Boss.Phase2", gamedataStatusEffectType.Misc, []);
    TandemVmAssert(TandemBosses.Mirrors(phase), "a phase effect: mirrored");
  }

  // Kind passes the rule the puppet's type, rarity and boss flag.
  public static func TestKindAsks() -> Void {
    TandemVmEqualStr(TandemBosses.Kind(null), "", "no puppet");
    let npc = new VmNpc();
    npc.vmType = gamedataNPCType.Cerberus;
    npc.vmRarity = gamedataNPCRarity.MaxTac;
    TandemVmEqualStr(TandemBosses.Kind(npc), "cerberus", "a Cerberus, MaxTac: its type first");
    npc.vmType = gamedataNPCType.Human;
    TandemVmEqualStr(TandemBosses.Kind(npc), "maxtac", "MaxTac");
    npc.vmRarity = gamedataNPCRarity.Boss;
    npc.vmBoss = true;
    TandemVmEqualStr(TandemBosses.Kind(npc), "boss", "a boss");
  }

  // A static native of ours (TandemNative.IsStarted), stubbed in script.
  public static func TestHeardNotStarted() -> Void {
    TandemBosses.Heard(null, n"CerberusComponent", null);
    TandemVmAssert(!TandemNative.IsStarted(), "the stub says not started");
    TandemVmSetInt("started", 1);
    TandemVmAssert(TandemNative.IsStarted(), "the stub says started");
  }
}

// The owner's side: Owner reads its boss's effects and weak spots, asks
// SayState, and sends what the rule says to send.
public class TandemVmTestBossOwner {
  public static func TestSaysMirroredEffects() -> Void {
    VmScene.Reset();
    let phase1 = VmScene.Record(t"Boss.Phase1", gamedataStatusEffectType.Misc, []);
    let burning = VmScene.Record(t"BaseStatusEffect.Burning", gamedataStatusEffectType.Burning, []);
    let npc = VmScene.Npc(1001ul, t"Character.Boss", new Vector4(0.0, 10.0, 0.0, 1.0));
    VmScene.Effects().Add(npc.GetEntityID(), phase1, EntityID.FromHash(0ul));
    VmScene.Effects().Add(npc.GetEntityID(), burning, EntityID.FromHash(0ul));
    VmScene.Pools().Set(npc.GetEntityID(), gamedataStatPoolType.Health, 80.0);
    let bosses = VmBosses.Bosses();
    let body = VmBosses.Body(bosses, npc, 7u, true);

    bosses.VmTestNow(10.0);
    bosses.VmTestOwner(body);
    TandemVmEqualStr(TandemVmGetStr("sent"), "7 0.80 Boss.Phase1 none", "its mirrored effects only (not Burning), its health as a fraction, no weak spots");
    TandemVmEqualStr(TandemBosses.Names(body.sentEffects), "Boss.Phase1", "what it said is kept");
    TandemVmAssert(body.sentAt == 10.0, "and when");
    TandemVmEqualStr(TandemBosses.Names(body.lastEffects), "Boss.Phase1 BaseStatusEffect.Burning", "every effect it wore, for the next tick's news");

    bosses.VmTestNow(11.0);
    bosses.VmTestOwner(body);
    TandemVmEqualInt(TandemVmGetInt("sends"), 1, "unchanged within 2 s: not said again");

    bosses.VmTestNow(12.5);
    bosses.VmTestOwner(body);
    TandemVmEqualInt(TandemVmGetInt("sends"), 2, "unchanged, 2 s on: said again");

    let phase2 = VmScene.Record(t"Boss.Phase2", gamedataStatusEffectType.Misc, []);
    VmScene.Effects().Add(npc.GetEntityID(), phase2, EntityID.FromHash(0ul));
    bosses.VmTestNow(12.6);
    bosses.VmTestOwner(body);
    TandemVmEqualInt(TandemVmGetInt("sends"), 3, "a new effect: said at once");
    TandemVmEqualStr(TandemVmGetStr("sent"), "7 0.80 Boss.Phase1 Boss.Phase2 none", "with it");
    TandemVmEqualStr(TandemVmGetStr("log"), "bosses: our boss 7 now 2 effect(s) Boss.Phase1 Boss.Phase2, weak spots none", "the change logged");
  }

  public static func TestSaysNothingOfTheDeadOrMaxTac() -> Void {
    VmScene.Reset();
    let npc = VmScene.Npc(1002ul, t"Character.MaxTac", new Vector4(0.0, 10.0, 0.0, 1.0));
    let bosses = VmBosses.Bosses();
    let body = VmBosses.Body(bosses, npc, 8u, true);
    body.kind = "maxtac";
    bosses.VmTestNow(10.0);
    bosses.VmTestOwner(body);
    TandemVmEqualInt(TandemVmGetInt("sends"), 0, "MaxTac: the bar only, no state");
    body.kind = "boss";
    VmScene.Pools().Set(npc.GetEntityID(), gamedataStatPoolType.Health, 0.0);
    bosses.VmTestOwner(body);
    TandemVmEqualInt(TandemVmGetInt("sends"), 0, "dead: no state");
    TandemVmRemove(npc);
    bosses.VmTestOwner(body);
    TandemVmEqualInt(TandemVmGetInt("sends"), 0, "gone from the world: no state");
  }
}

// A proxy's side: Take and Wear wait for WearReady, then make the proxy wear
// its owner's effects (on and off) and report what it could not.
public class TandemVmTestBossProxy {
  public static func TestWearsTheOwnersWord() -> Void {
    VmScene.Reset();
    let phase1 = VmScene.Record(t"Boss.Phase1", gamedataStatusEffectType.Misc, []);
    let phase2 = VmScene.Record(t"Boss.Phase2", gamedataStatusEffectType.Misc, []);
    let attach = VmScene.Record(t"Boss.AttachPhase", gamedataStatusEffectType.Misc, []);
    let proxy = VmScene.Npc(2001ul, t"Character.Boss", new Vector4(0.0, 10.0, 0.0, 1.0));
    VmScene.Effects().Add(proxy.GetEntityID(), attach, EntityID.FromHash(0ul));
    VmScene.Pools().Set(proxy.GetEntityID(), gamedataStatPoolType.Health, 80.0);
    let word = new VmBossWord();
    word.effects = [t"Boss.Phase1", t"Boss.Phase2"];
    TandemVmSet("word", word);
    let bosses = VmBosses.Bosses();
    let body = VmBosses.Body(bosses, proxy, 9u, false);

    let event: TandemFightEvent;
    event.kind = 16;
    event.npc = 9u;
    event.damage = 0.5;
    bosses.VmTestNow(20.0);
    bosses.Take(event, null);
    TandemVmAssert(body.pending && body.heard && body.wordHealth == 0.5 && body.pendingSince == 20.0, "the word is pending, said at 50%");
    TandemVmEqualStr(VmScene.Effects().On(proxy.GetEntityID()), "Boss.AttachPhase", "its health (80%) is not the word's yet: nothing worn");

    bosses.VmTestNow(20.6);
    bosses.VmTestWear(body);
    TandemVmAssert(!body.pending, "0.5 s on: worn");
    TandemVmEqualStr(VmScene.Effects().On(proxy.GetEntityID()), "Boss.Phase1 Boss.Phase2", "its own attach-time effect off, the owner's on");
    TandemVmEqualStr(TandemBosses.Names(body.worn), "Boss.Phase1 Boss.Phase2", "what it wears now is kept");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "every record known: no fallback");

    word.effects = [t"Boss.Phase2"];
    body.pending = true;
    body.wordHealth = 0.8;
    bosses.VmTestWear(body);
    TandemVmEqualStr(VmScene.Effects().On(proxy.GetEntityID()), "Boss.Phase2", "at the word's health: worn at once, Phase1 off");
  }

  public static func TestUnknownRecordsFallBack() -> Void {
    VmScene.Reset();
    let proxy = VmScene.Npc(2002ul, t"Character.Boss", new Vector4(0.0, 10.0, 0.0, 1.0));
    let word = new VmBossWord();
    word.effects = [t"Boss.NotHere"];
    TandemVmSet("word", word);
    let bosses = VmBosses.Bosses();
    let body = VmBosses.Body(bosses, proxy, 10u, false);
    body.pending = true;
    body.wordHealth = -1.0;
    bosses.VmTestNow(5.0);
    bosses.VmTestWear(body);
    TandemVmEqualStr(VmScene.Effects().On(proxy.GetEntityID()), "none", "an unknown record is not applied");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "said once, as a fallback");
    TandemVmEqualStr(TandemVmGetStr("fallback"), "boss state: npc 10: 1 of its owner's effect records are unknown here: its proxy shows its own", "which and why");
    body.pending = true;
    bosses.VmTestWear(body);
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "not said twice");
  }

  // Weak spots the proxy does not have: one fallback for the body, the
  // first said (Spots runs before the unknown records are counted).
  public static func TestMissingWeakSpotsFallBack() -> Void {
    VmScene.Reset();
    let proxy = VmScene.Npc(2003ul, t"Character.Boss", new Vector4(0.0, 10.0, 0.0, 1.0));
    let word = new VmBossWord();
    word.effects = [t"Boss.NotHere"];
    word.spots = [40, 0];
    TandemVmSet("word", word);
    let bosses = VmBosses.Bosses();
    let body = VmBosses.Body(bosses, proxy, 14u, false);
    body.pending = true;
    body.wordHealth = -1.0;
    body.seenAt = 0.0;
    bosses.VmTestNow(5.0);
    bosses.VmTestWear(body);
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "one fallback for the body");
    TandemVmEqualStr(TandemVmGetStr("fallback"), "boss state: npc 14: 0 weak spots here, 2 on its owner's: the ones past the shorter list are its own", "the weak spots'");
    TandemVmEqualInt(TandemVmGetInt("logs"), 0, "nothing worn: nothing logged");
  }

  // Oda's mask attached 1 s after his body (soak-guest 2026-12-25): the
  // word said before it waits for it, a broken one broken here then.
  public static func TestLateWeakSpotTakesTheWord() -> Void {
    VmScene.Reset();
    let proxy = VmScene.Npc(2004ul, t"Character.Boss", new Vector4(0.0, 10.0, 0.0, 1.0));
    let word = new VmBossWord();
    word.spots = [40];
    TandemVmSet("word", word);
    let bosses = VmBosses.Bosses();
    let body = VmBosses.Body(bosses, proxy, 15u, false);
    body.seenAt = 20.0;
    body.pending = true;
    body.wordHealth = -1.0;
    bosses.VmTestNow(20.0);
    bosses.VmTestWear(body);
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "its body is just here: no fallback yet");
    TandemVmAssert(body.spotsLate, "its weak spot waited for");

    let spot = new WeakspotObject();
    TandemVmPlace(spot, EntityID.FromHash(2005ul), new Vector4(0.0, 10.0, 1.5, 1.0), 0.0);
    VmScene.Pools().Set(spot.GetEntityID(), gamedataStatPoolType.WeakspotHealth, 100.0);
    proxy.vmSpots = new VmWeakspots();
    ArrayPush(proxy.vmSpots.vmSpots, spot);
    bosses.VmTestNow(21.0);
    bosses.VmTestLateSpots(body);
    TandemVmEqualInt(Cast<Int32>(TandemWeakSpots.Health(GetGameInstance(), spot)), 40, "attached: at its owner's health");
    TandemVmAssert(!body.spotsLate, "all here: no longer waited for");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "and no fallback");
  }

  // Never there: the fallback, once its wait is over.
  public static func TestWeakSpotThatNeverComesFallsBack() -> Void {
    VmScene.Reset();
    let proxy = VmScene.Npc(2006ul, t"Character.Boss", new Vector4(0.0, 10.0, 0.0, 1.0));
    let word = new VmBossWord();
    word.spots = [40];
    TandemVmSet("word", word);
    let bosses = VmBosses.Bosses();
    let body = VmBosses.Body(bosses, proxy, 16u, false);
    body.seenAt = 20.0;
    body.spotsLate = true;
    bosses.VmTestNow(24.9);
    bosses.VmTestLateSpots(body);
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "4.9 s after its body: waited for");
    bosses.VmTestNow(25.1);
    bosses.VmTestLateSpots(body);
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "5 s: said");
    TandemVmAssert(!body.spotsLate, "and waited for no more");
  }
}

// The NPCs' proxies as Killed reads them.
public class VmNpcs extends TandemNpcs {
  public let vmProxy: EntityID;

  public func ProxyEntity(npc: Uint32) -> EntityID {
    return this.vmProxy;
  }
}

// A proxy's owner says its boss's scripted kill takes our V: our V goes
// where its owner's target went, facing as it faced.
public class TandemVmTestBossKill {
  public static func TestScriptedKillMovesOurV() -> Void {
    VmScene.Reset();
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let bosses = VmBosses.Bosses();
    let npcs = new VmNpcs();
    let event: TandemFightEvent;
    event.kind = 17;
    event.npc = 21u;
    event.x = 10.0;
    event.y = 20.0;
    event.z = 1.5;
    bosses.Killed(event, npcs);
    TandemVmEqualStr(TandemVmGetStr("log"), "bosses: npc 21's scripted kill of our V dropped (no proxy of it here)", "no proxy: dropped");
    TandemVmAssert(player.GetWorldPosition().X == 0.0, "not moved");

    npcs.vmProxy = EntityID.FromHash(3100ul);
    bosses.Killed(event, npcs);
    let at = player.GetWorldPosition();
    TandemVmAssert(at.X == 10.0 && at.Y == 20.0 && at.Z == 1.5, "our V where its owner's target went");
    TandemVmAssert(FromVariant<Int32>(TandemVmNative(player, "teleports")) == 1, "one teleport");
    TandemVmEqualStr(TandemVmGetStr("log"), "bosses: npc 21's scripted kill sends our V to 10 20 1.5, as its owner's game did its puppet", "said");
  }
}

// Both: Sample asks BarWanted for each boss near our V and queues the game's
// BossCombatNotifier on our V when the answer changes; Hurt and
// NearestFighting count the hits our V took near a boss.
public class TandemVmTestBossBar {
  public static func TestBarFollowsTheFight() -> Void {
    VmScene.Reset();
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let proxy = VmScene.Npc(3001ul, t"Character.Boss", new Vector4(0.0, 30.0, 0.0, 1.0));
    proxy.vmBoss = true;
    proxy.vmHighLevel = gamedataNPCHighLevelState.Combat;
    proxy.vmAttitude.vmTowards = EAIAttitude.AIA_Hostile;
    let bosses = VmBosses.Bosses();
    let body = VmBosses.Body(bosses, proxy, 11u, false);

    bosses.VmTestSample();
    TandemVmEqualStr(VmBosses.Notices(player), "shown", "a hostile boss fighting 30 m away: its bar asked on our HUD");
    TandemVmAssert(body.barSaid, "and remembered");
    bosses.VmTestSample();
    TandemVmEqualStr(VmBosses.Notices(player), "shown", "not asked twice");

    proxy.vmHighLevel = gamedataNPCHighLevelState.Relaxed;
    bosses.VmTestSample();
    TandemVmEqualStr(VmBosses.Notices(player), "shown ended", "out of combat: let go");

    proxy.vmHighLevel = gamedataNPCHighLevelState.Combat;
    let hide = VmScene.Record(t"Chimera.HideBossHealthBar", gamedataStatusEffectType.Misc, []);
    VmScene.Effects().Add(proxy.GetEntityID(), hide, EntityID.FromHash(0ul));
    bosses.VmTestSample();
    TandemVmEqualStr(VmBosses.Notices(player), "shown ended", "a boss that hides its bar: none");

    VmScene.Effects().RemoveStatusEffect(proxy.GetEntityID(), t"Chimera.HideBossHealthBar");
    proxy.vmAttitude.vmTowards = EAIAttitude.AIA_Friendly;
    bosses.VmTestSample();
    TandemVmEqualStr(VmBosses.Notices(player), "shown ended", "a friendly one: none");
  }

  // A bar still wanted that the game took down (a boss fighting the other
  // V left our V's threats: BossHealthBarGameController's RemoveBoss) is
  // asked again (KeepBar; cerberus on the host, 2026-11-29).
  public static func TestBarAskedAgainWhenTheGameTookItDown() -> Void {
    VmScene.Reset();
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let proxy = VmScene.Npc(3201ul, t"Character.Boss", new Vector4(0.0, 30.0, 0.0, 1.0));
    proxy.vmBoss = true;
    proxy.vmHighLevel = gamedataNPCHighLevelState.Combat;
    proxy.vmAttitude.vmTowards = EAIAttitude.AIA_Hostile;
    let bosses = VmBosses.Bosses();
    VmBosses.Body(bosses, proxy, 21u, false);
    bosses.VmTestSample();
    TandemVmEqualStr(VmBosses.Notices(player), "shown", "asked");
    TandemVmSetInt("hudTookBarDown", 1);
    bosses.VmTestSample();
    TandemVmEqualStr(VmBosses.Notices(player), "shown shown", "taken down by the game: asked again");
    TandemVmSetInt("hudTookBarDown", 0);
    bosses.VmTestSample();
    TandemVmEqualStr(VmBosses.Notices(player), "shown shown", "up again: not asked");
  }

  // Held by the HUD's bar and hidden: vanilla's AddBoss does nothing for it,
  // so the notice alone was sent for ever (boss-smasher, boss-animals,
  // 2026-12-25). Unfolded again instead.
  public static func TestAHeldBarHiddenIsPutUpAgain() -> Void {
    VmScene.Reset();
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let proxy = VmScene.Npc(3202ul, t"Character.Boss", new Vector4(0.0, 30.0, 0.0, 1.0));
    proxy.vmBoss = true;
    proxy.vmHighLevel = gamedataNPCHighLevelState.Combat;
    proxy.vmAttitude.vmTowards = EAIAttitude.AIA_Hostile;
    let bosses = VmBosses.Bosses();
    VmBosses.Body(bosses, proxy, 22u, false);
    bosses.VmTestSample();
    TandemVmSetInt("reshown", 0);
    TandemVmSetInt("hudHolds", 1);
    bosses.VmTestSample();
    TandemVmEqualInt(TandemVmGetInt("reshown"), 0, "up: left alone");
    TandemVmSetInt("hudTookBarDown", 1);
    bosses.VmTestSample();
    TandemVmSetInt("hudTookBarDown", 0);
    TandemVmSetInt("hudHolds", 0);
    TandemVmEqualInt(TandemVmGetInt("reshown"), 1, "held and hidden: put up again");
    TandemVmEqualStr(VmBosses.Notices(player), "shown", "no notice it would not hear");
  }

  // Two at once, the bar hidden while it showed the second: put up again for
  // that one, not the first of our list; for the first once the second no
  // longer fights.
  public static func TestTwoBossesTheBarStaysOnTheOneShown() -> Void {
    VmScene.Reset();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let bosses = VmBosses.Bosses();
    let first = VmScene.Npc(3211ul, t"Character.Boss", new Vector4(0.0, 30.0, 0.0, 1.0));
    let second = VmScene.Npc(3212ul, t"Character.Boss2", new Vector4(0.0, 40.0, 0.0, 1.0));
    let both: array<ref<VmNpc>> = [first, second];
    for npc in both {
      npc.vmBoss = true;
      npc.vmHighLevel = gamedataNPCHighLevelState.Combat;
      npc.vmAttitude.vmTowards = EAIAttitude.AIA_Hostile;
    }
    VmBosses.Body(bosses, first, 31u, false);
    let last = VmBosses.Body(bosses, second, 32u, false);
    bosses.VmTestSample();
    TandemVmSetInt("reshown", 0);
    TandemVmSetInt("hudHolds", 1);
    TandemVmSetInt("hudTookBarDown", 1);
    TandemVmSet("hudShows", second);
    bosses.VmTestSample();
    TandemVmEqualInt(TandemVmGetInt("reshown"), 1, "put up once");
    TandemVmAssert(TandemVmGet("hudShows") == second, "for the one it showed");
    last.barSaid = false;
    second.vmHighLevel = gamedataNPCHighLevelState.Relaxed;
    bosses.VmTestSample();
    TandemVmAssert(TandemVmGet("hudShows") == first, "the second out of the fight: the first's");
    TandemVmSetInt("hudTookBarDown", 0);
    TandemVmSetInt("hudHolds", 0);
    TandemVmSet("hudShows", null);
  }

  // A boss whose bar we asked ends it when it dies, or once it is gone from
  // the world, as vanilla on a boss's death; never twice.
  public static func TestBarEndsOnDeathOrGone() -> Void {
    VmScene.Reset();
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let boss = VmScene.Npc(3101ul, t"Character.Boss", new Vector4(0.0, 30.0, 0.0, 1.0));
    boss.vmBoss = true;
    boss.vmHighLevel = gamedataNPCHighLevelState.Combat;
    boss.vmAttitude.vmTowards = EAIAttitude.AIA_Hostile;
    let other = VmScene.Npc(3102ul, t"Character.Boss2", new Vector4(0.0, 40.0, 0.0, 1.0));
    other.vmBoss = true;
    other.vmHighLevel = gamedataNPCHighLevelState.Combat;
    other.vmAttitude.vmTowards = EAIAttitude.AIA_Hostile;
    let bosses = VmBosses.Bosses();
    VmBosses.Body(bosses, boss, 15u, false);
    VmBosses.Body(bosses, other, 16u, false);
    bosses.VmTestSample();
    TandemVmEqualStr(VmBosses.Notices(player), "shown shown", "both bars asked");

    VmScene.Pools().Set(boss.GetEntityID(), gamedataStatPoolType.Health, 0.0);
    bosses.VmTestSample();
    TandemVmEqualStr(VmBosses.Notices(player), "shown shown ended", "the dead one's ends");
    TandemVmAssert(StrContains(TandemVmGetStr("log"), "let go (died)"), "said: " + TandemVmGetStr("log"));

    TandemVmRemove(other);
    bosses.VmTestSample();
    TandemVmEqualStr(VmBosses.Notices(player), "shown shown ended ended", "the one gone from the world ends");
    TandemVmAssert(StrContains(TandemVmGetStr("log"), "let go (gone)"), "said: " + TandemVmGetStr("log"));
    bosses.VmTestSample();
    TandemVmEqualStr(VmBosses.Notices(player), "shown shown ended ended", "not twice");
  }

  // A boss the game gives no bar (neither rarity Boss nor MaxTac: vanilla's
  // AddBoss refuses it) gets none asked, nor asked again (boss-cerberus,
  // 2026-12-01: asked every 0.5 s, never shown).
  public static func TestNoBarForABarlessBoss() -> Void {
    VmScene.Reset();
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let npc = VmScene.Npc(3301ul, t"Character.Boss", new Vector4(0.0, 30.0, 0.0, 1.0));
    npc.vmHighLevel = gamedataNPCHighLevelState.Combat;
    npc.vmAttitude.vmTowards = EAIAttitude.AIA_Hostile;
    let bosses = VmBosses.Bosses();
    VmBosses.Body(bosses, npc, 31u, false);
    TandemVmSetInt("hudTookBarDown", 1);
    bosses.VmTestSample();
    bosses.VmTestSample();
    TandemVmSetInt("hudTookBarDown", 0);
    TandemVmEqualStr(VmBosses.Notices(player), "none", "no bar asked");
  }

  // A dead boss whose bar our HUD holds, though we never asked it (vanilla's
  // own, asked by our V's damage on it), ends it too (boss-oda, 2026-12-01).
  public static func TestHeldBarEndsOnDeath() -> Void {
    VmScene.Reset();
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let boss = VmScene.Npc(3302ul, t"Character.Boss", new Vector4(0.0, 30.0, 0.0, 1.0));
    boss.vmBoss = true;
    let bosses = VmBosses.Bosses();
    VmBosses.Body(bosses, boss, 32u, false);
    bosses.VmTestSample();
    TandemVmEqualStr(VmBosses.Notices(player), "none", "out of a fight: none asked");
    TandemVmSetInt("hudHolds", 1);
    VmScene.Pools().Set(boss.GetEntityID(), gamedataStatPoolType.Health, 0.0);
    bosses.VmTestSample();
    TandemVmSetInt("hudHolds", 0);
    TandemVmEqualStr(VmBosses.Notices(player), "ended", "its death ends the bar the HUD holds");
  }

  public static func TestHitsNearTheNearestFight() -> Void {
    VmScene.Reset();
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let near = VmScene.Npc(3002ul, t"Character.Boss", new Vector4(0.0, 20.0, 0.0, 1.0));
    let far = VmScene.Npc(3003ul, t"Character.Boss", new Vector4(0.0, 50.0, 0.0, 1.0));
    near.vmHighLevel = gamedataNPCHighLevelState.Combat;
    far.vmHighLevel = gamedataNPCHighLevelState.Combat;
    let bosses = VmBosses.Bosses();
    let farBody = VmBosses.Body(bosses, far, 12u, false);
    let nearBody = VmBosses.Body(bosses, near, 13u, false);

    bosses.VmTestSample();
    VmScene.Pools().Set(player.GetEntityID(), gamedataStatPoolType.Health, 90.0);
    bosses.VmTestSample();
    TandemVmEqualInt(nearBody.hitsOnUs, 1, "our V hurt: counted on the nearest fighting boss");
    TandemVmEqualInt(farBody.hitsOnUs, 0, "not on the farther one");
    bosses.VmTestSample();
    TandemVmEqualInt(nearBody.hitsOnUs, 1, "no new loss: no new hit");
  }
}

// The HUD's bar (Codeware's inkSystem, none in the VM): up as asked, unless
// a test says the game took it down ("hudTookBarDown").
@replaceMethod(TandemBosses)
public static func BarShown() -> Bool {
  return TandemVmGetInt("hudTookBarDown") == 0;
}

@replaceMethod(TandemBosses)
public static func Reshow(npc: ref<NPCPuppet>) -> Bool {
  TandemVmSetInt("reshown", TandemVmGetInt("reshown") + 1);
  TandemVmSet("hudShows", npc);
  return true;
}

// The boss the HUD's bar shows, or showed as it was hidden ("hudShows").
@replaceMethod(TandemBosses)
public static func BarBoss() -> ref<NPCPuppet> {
  return TandemVmGet("hudShows") as NPCPuppet;
}

// Whether the HUD's bar holds a boss we did not ask ("hudHolds").
@replaceMethod(TandemBosses)
public static func BarHolds(npc: ref<NPCPuppet>) -> Bool {
  return TandemVmGetInt("hudHolds") != 0;
}
