// scripts/tandem/PuppetDriving.reds' DrivePuppets outside the game: what a remote
// player's puppet is due each tick, against core's rules (TandemPuppetRules,
// core/src/puppet_rules.cpp).

// The rules as core/src/puppet_rules.cpp answers them; the session's word
// on the puppet's player ("seatChanges", "mirror", "snap").
public abstract class VmStubsPuppets {
  // The plugin's AttachController refusal (hooks.cpp): nothing to keep here.
  public static func TandemNative_KeepPuppetController(player: Uint32, keep: Bool) -> Void {}

  public static func TandemPuppetRules_KeepsBody(mirror: Bool, controlled: Bool, mounted: Bool, inWorkspot: Bool, busy: Bool) -> Bool {
    return !mirror && controlled && !mounted && !inWorkspot && !busy;
  }

  public static func TandemPuppetRules_LookStep(dressed: Bool, lookChanged: Bool, bodyOn: Bool, lookRetryAt: Float, now: Float) -> Int32 {
    if !dressed {
      return 1;
    }
    if lookChanged {
      return 2;
    }
    return !bodyOn && now >= lookRetryAt ? 3 : 0;
  }

  public static func TandemPuppetRules_DressStep(clothesOn: Bool, waited: Float, again: Bool, needed: Bool) -> Int32 {
    if clothesOn || needed {
      return 1;
    }
    return waited >= (again ? 1.5 : 3.0) ? 2 : 0;
  }

  // The plugin's memory of what each body wears, as puppets::ShapeSteps has
  // it: "shape" is a region and a target.
  public static func TandemNative_TakeShape(entity: ref<Entity>, player: Uint32, chestCovered: Bool) -> array<CName> {
    TandemVmSetInt("chest covered", chestCovered ? 1 : 0);
    let steps: array<CName>;
    if TandemVmGetInt("shape") > 0 && TandemVmGetInt("shape worn") != TandemVmGetInt("shape") {
      ArrayPush(steps, n"eyes");
      ArrayPush(steps, TandemVmGetInt("shape") == 1 ? n"h011" : n"None");
      TandemVmSetInt("shape worn", TandemVmGetInt("shape"));
    }
    return steps;
  }

  // Each pair of feet asked for ("feet busy" times refused first).
  public static func TandemNative_WearFeet(entity: ref<Entity>, player: Uint32, shod: Bool) -> Int32 {
    if TandemVmGetInt("feet busy") > 0 {
      TandemVmSetInt("feet busy", TandemVmGetInt("feet busy") - 1);
      return -2;
    }
    TandemVmSetStr("feet", TandemVmGetStr("feet") + (shod ? "shoes " : "bare "));
    return 0;
  }

  public static func Entity_ApplyMorphTarget(target: CName, region: CName, value: Float) -> Bool {
    TandemVmSetStr("morph", s"\(NameToString(region))=\(NameToString(target))@\(value)");
    return TandemVmGetInt("no morphs") == 0;
  }

  public static func TandemPuppetRules_StandsIn(record: String) -> Bool {
    return StrBeginsWith(record, "Character.TandemPuppet") && NotEquals(record, "Character.TandemPuppetTest");
  }

  public static func TandemPuppetRules_ArmStep(dressed: Bool, heldChanged: Bool, armCheckAt: Float, now: Float, handBusy: Bool) -> Int32 {
    if !dressed || handBusy {
      return 0;
    }
    if heldChanged {
      return 1;
    }
    return armCheckAt > 0.0 && now >= armCheckAt ? 2 : 0;
  }

  public static func TandemPuppetRules_Reseats(dressed: Bool, seatChanged: Bool) -> Bool {
    return dressed && seatChanged;
  }

  public static func TandemPuppetRules_YieldsSeat(yielded: Bool, driverSeat: Bool, claimed: Bool) -> Bool {
    return claimed && !yielded && !driverSeat;
  }

  public static func TandemPuppetRules_SeatStep(wantsSeat: Bool, seatRetryAt: Float, seated: Bool, seatCheckAt: Float, now: Float) -> Int32 {
    if wantsSeat && now >= seatRetryAt {
      return 1;
    }
    return seated && seatCheckAt > 0.0 && now >= seatCheckAt ? 2 : 0;
  }

  public static func TandemPuppetRules_FollowsCar(car: Bool, ourWheel: Bool) -> Bool {
    return car && !ourWheel;
  }

  public static func TandemPuppetRules_Posed(dressed: Bool, mirror: Bool) -> Bool {
    return dressed && !mirror;
  }

  public static func TandemPuppetRules_ReattachDue(controlled: Bool, reattachAt: Float, now: Float) -> Bool {
    return !controlled && reattachAt > 0.0 && now > reattachAt;
  }

  public static func TandemPuppetRules_ControllerDue(mirror: Bool, controlled: Bool, wants: Bool, seatMoving: Bool) -> Bool {
    return !mirror && !controlled && wants && !seatMoving;
  }

  // core/src/puppet_rules.cpp as is.
  public static func TandemPuppetRules_PutThere(metres: Float, seconds: Float) -> Bool {
    return metres >= 8.0 && metres > 60.0 * MaxF(seconds, 0.0);
  }

  public static func TandemPuppetRules_JumpOf(wasPut: Bool, metres: Float, watches: Bool, tier: Int32, hidden: Bool, unseen: Bool) -> Int32 {
    if watches {
      return 0;
    }
    if wasPut && metres >= 8.0 && tier < 3 && !hidden && !unseen {
      return 2;
    }
    return metres > 25.0 ? 1 : 0;
  }

  public static func TandemPuppetRules_GuestUnseen(inQuest: Bool, fights: Bool, tier: Int32, metres: Float) -> Bool {
    return inQuest && (!fights || tier >= 3) && metres <= 60.0;
  }

  public static func TandemPuppetRules_GlitchOnScreen(watches: Bool, tier: Int32, moment: Bool) -> Bool {
    return !watches && !moment && tier < 3;
  }

  public static func TandemPuppetRules_ArrivalDue(arrivalAt: Float, now: Float) -> Bool {
    return arrivalAt > 0.0 && now >= arrivalAt;
  }

  public static func TandemPuppetRules_ColliderOff(off: Bool, flat: Float, rise: Float) -> Bool {
    if flat < 0.0 || AbsF(rise) > (off ? 3.2 : 2.2) {
      return false;
    }
    return flat <= (off ? 2.5 : 1.5);
  }

  public static func TandemPuppetRules_ObstacleOn(mounted: Bool, away: Bool) -> Bool {
    return !mounted && !away;
  }

  public static func TandemNative_RemoteAppearanceChanges(player: Uint32) -> Int32 {
    return TandemVmGetInt("lookChanges");
  }

  // Their clothes (none, or with "tee" a shirt), and what the plugin answers a look asked of
  // their puppet: the keys scheduled, or -2, it wears another look
  // (engine/look.cpp, puppets::RelookStep).
  public static func TandemNative_RemoteItems(player: Uint32) -> array<TweakDBID> {
    let items: array<TweakDBID>;
    if TandemVmGetInt("tee") > 0 {
      ArrayPush(items, t"Items.VmTee");
    }
    if TandemVmGetInt("shoes") > 0 {
      ArrayPush(items, t"Items.VmShoes");
    }
    return items;
  }

  public static func TandemNative_ApplyRemoteLook(entity: ref<Entity>, player: Uint32) -> Int32 {
    TandemVmSetInt("looksAsked", TandemVmGetInt("looksAsked") + 1);
    return TandemVmGetInt("lookKeys");
  }

  public static func TandemNative_RemoteHeldChanges(player: Uint32) -> Int32 {
    return 0;
  }

  public static func TandemNative_RemoteSeatChanges(player: Uint32) -> Int32 {
    return TandemVmGetInt("seatChanges");
  }

  public static func TandemNative_RemoteSeatOwner(player: Uint32) -> Uint32 {
    return Cast<Uint32>(TandemVmGetInt("seatOwner"));
  }

  // The mirror experiment on: no pose (Pose needs the whole rig).
  public static func TandemNative_IsMirror() -> Bool {
    return true;
  }

  public static func TandemNative_WantsController(player: Uint32) -> Bool {
    return TandemVmGetInt("wants none") == 0;
  }

  // core/src/puppet_rules.cpp as is.
  public static func TandemPuppetRules_LostController(controlled: Bool, ours: Bool, held: Bool) -> Bool {
    return controlled && !ours && !held;
  }

  public static func TandemPuppetRules_LostForGood(lostFor: Float) -> Bool {
    return lostFor >= 3.0;
  }

  public static func TandemPuppetRules_LostCheck() -> Float {
    return 0.5;
  }

  public static func TandemPresence_Health(player: Uint32) -> Float {
    return 1.0;
  }

  public static func TandemNative_AttachController(player: Uint32, entity: ref<Entity>) -> Bool {
    TandemVmSetInt("attached", TandemVmGetInt("attached") + 1);
    // ("idle gives way": the engine refuses ours only to one of a priority.)
    if TandemVmGetInt("idle gives way") == 1 && Equals(TandemVmGetStr("driver"), "2") {
      TandemVmSetStr("driver", "");
    }
    return true;
  }

  // Ours, unless a test says whose ("driver": 0 none, 2 + the game's type).
  public static func TandemNative_BodyDriver(entity: ref<Entity>) -> Int32 {
    return StrLen(TandemVmGetStr("driver")) > 0 ? StringToInt(TandemVmGetStr("driver"), 1) : 1;
  }

  public static func TandemNative_RemotePlacement(player: Uint32) -> Int32 {
    return 0;
  }

  public static func TandemNative_TakeSnap(player: Uint32) -> Bool {
    TandemVmSetInt("snapsAsked", TandemVmGetInt("snapsAsked") + 1);
    return false;
  }
}

// The switch itself is the game's (its components, its AI, vanilla's
// incapacitated state): recorded here, what DriveContact asks of it tested.
@replaceMethod(TandemPuppetDriving)
public static func SetCollider(body: ref<NPCPuppet>, on: Bool) -> String {
  TandemVmSetStr("collider", on ? "on" : "off");
  return " AI collider";
}

@addMethod(TandemSystem)
public func VmTestPuppet(player: Uint32, body: ref<Entity>) -> ref<TandemPuppet> {
  let puppet = new TandemPuppet();
  puppet.player = player;
  puppet.id = body.GetEntityID();
  puppet.dressed = true;
  puppet.bodyOn = true;
  puppet.grouped = true;
  ArrayPush(this.m_puppets, puppet);
  return puppet;
}

// Our game's own censorship is the game's (its customization system): what
// their game shows, as it is.
@replaceMethod(TandemOutfit)
public static func Modest(game: GameInstance, records: array<TweakDBID>) -> array<TweakDBID> {
  return records;
}

@addMethod(TandemSystem)
public func VmTestRebuilds() -> array<Uint32> {
  return this.m_rebuild;
}

@addMethod(TandemSystem)
public func VmTestDrive() -> Void {
  TandemPuppetDriving.DrivePuppets(this);
}

public class TandemVmTestPuppets {
  // Off a seat: its movement controller back once on foot, half a second
  // on; its arrival faded in when due; a snap asked of a controlled body
  // only.
  public static func TestControllerBackAndArrival() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    let body = VmScene.Npc(9101ul, t"Character.TandemPuppet", new Vector4(0.0, 5.0, 0.0, 1.0));
    let puppet = system.VmTestPuppet(5u, body);
    puppet.reattachAt = 1.0;
    puppet.arrivalAt = 2.0;
    TandemVmSetTime(0.5);
    system.VmTestDrive();
    TandemVmEqualInt(TandemVmGetInt("attached"), 0, "not yet: not on foot long enough");
    TandemVmEqualInt(TandemVmGetInt("snapsAsked"), 0, "no snap asked of a body not controlled");
    TandemVmSetTime(1.5);
    system.VmTestDrive();
    TandemVmEqualInt(TandemVmGetInt("attached"), 1, "back on foot: its controller back");
    TandemVmAssert(puppet.controlled && puppet.reattachAt == 0.0, "controlled, once");
    TandemVmEqualStr(TandemVmGetStr("log"), "player 5: on foot again, movement controller back (true)", "said");
    TandemVmEqualInt(TandemVmGetInt("snapsAsked"), 1, "a snap asked now it is controlled");
    TandemVmSetTime(2.5);
    system.VmTestDrive();
    TandemVmAssert(puppet.arrivalAt == 0.0, "arrived");
    TandemVmEqualStr(TandemVmGetStr("log"), "player 5: arrived, faded in", "faded in, said");
    let shown = (system.Visibility() as VmVisibility).vmLog;
    TandemVmEqualStr(shown[ArraySize(shown) - 1], "-5 arrival", "its arrival's hide lifted");
  }

  // Out of its seat, the game's own controller left on its body
  // (seat-exit-ways, 2026-12-24): handed over is not said "back", ours is
  // handed over once more, then its body is built again.
  public static func TestFrozenOnFootGetsANewBody() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    VmScene.Player(9104ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let body = VmScene.Npc(9101ul, t"Character.TandemPuppet", new Vector4(0.0, 5.0, 0.0, 1.0));
    let puppet = system.VmTestPuppet(5u, body);
    let entities = GameInstance.GetDynamicEntitySystem();
    TandemVmSetInt("attached", 0);
    TandemVmSetInt("fallbacks", 0);
    TandemVmSetStr("driver", "3");
    puppet.footAt = 10.0;
    puppet.reattachAt = 10.5;
    TandemVmSetTime(10.6);
    TandemPuppetDriving.Attach(puppet, entities);
    TandemVmAssert(!puppet.controlled, "handed over, not on");
    TandemVmEqualStr(TandemVmGetStr("log"), "player 5: on foot again, movement controller back (false), the game's own on its body (type 1)", "said as it is");
    TandemPuppetDriving.OnFoot(system, puppet, entities, false);
    TandemVmEqualInt(TandemVmGetInt("attached"), 1, "not yet a second");
    TandemVmSetTime(11.1);
    TandemPuppetDriving.OnFoot(system, puppet, entities, false);
    TandemVmEqualInt(TandemVmGetInt("attached"), 2, "handed over again");
    TandemPuppetDriving.OnFoot(system, puppet, entities, false);
    TandemVmEqualInt(TandemVmGetInt("attached"), 2, "once");
    TandemVmSetTime(12.6);
    TandemPuppetDriving.OnFoot(system, puppet, entities, false);
    TandemVmAssert(ArrayContains(system.VmTestRebuilds(), 5u), "a new body");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "said");
    TandemVmAssert(puppet.footAt == 0.0, "watched no more");
    TandemVmSetStr("driver", "");
  }

  // The car that touched it (garage-summon, 2026-12-26): its reaction plays
  // for some seconds, ours refused meanwhile, then the idle controller is left
  // on the body: ours is put back then, no new body.
  public static func TestReactionOverOursIsBack() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    VmScene.Player(9104ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let body = VmScene.Npc(9101ul, t"Character.TandemPuppet", new Vector4(0.0, 5.0, 0.0, 1.0));
    let puppet = system.VmTestPuppet(5u, body);
    puppet.controlled = true;
    let entities = GameInstance.GetDynamicEntitySystem();
    TandemVmSetInt("attached", 0);
    TandemVmSetInt("fallbacks", 0);
    TandemVmSetInt("idle gives way", 1);
    TandemVmSetStr("driver", "3");
    let t = 20.0;
    while t < 30.0 {
      if t == 24.75 {
        TandemVmSetStr("driver", "2");
      }
      TandemVmSetTime(t);
      TandemPuppetDriving.WatchLost(system, puppet, entities, false);
      TandemPuppetDriving.OnFoot(system, puppet, entities, false);
      if t < 24.75 {
        TandemVmEqualInt(TandemVmGetInt("attached"), 0, "not handed over while it plays");
      }
      t += 0.25;
    }
    TandemVmEqualInt(TandemVmGetInt("attached"), 1, "handed over once it is over");
    TandemVmAssert(puppet.controlled && puppet.lostAt == 0.0 && puppet.footAt == 0.0, "ours again");
    TandemVmAssert(ArraySize(system.VmTestRebuilds()) == 0, "no new body");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "nothing degraded");
    TandemVmSetInt("idle gives way", 0);
    TandemVmSetStr("driver", "");
  }

  // Out of its seat, the seat's controller gone from it, then a reaction takes
  // it (a car's touch) before ours is on (wheels-guest, 2026-12-27) or after
  // (police-host-roadblock, 2026-12-26): waited for, no new body.
  public static func TestReactionJustOutOfASeat() -> Void {
    TandemVmTestPuppets.ReactionOutOfASeat("2");
    TandemVmTestPuppets.ReactionOutOfASeat("");
  }

  // `first`: whose controller is on it as it stands up.
  private static func ReactionOutOfASeat(first: String) -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    VmScene.Player(9104ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let body = VmScene.Npc(9101ul, t"Character.TandemPuppet", new Vector4(0.0, 5.0, 0.0, 1.0));
    let puppet = system.VmTestPuppet(5u, body);
    let entities = GameInstance.GetDynamicEntitySystem();
    TandemVmSetInt("fallbacks", 0);
    TandemVmSetInt("attached", 0);
    TandemVmSetInt("idle gives way", 1);
    puppet.footAt = 20.0;
    TandemVmSetStr("driver", first);
    TandemVmSetTime(20.05);
    TandemPuppetDriving.OnFoot(system, puppet, entities, false);
    TandemVmSetStr("driver", "3");
    let t = 20.25;
    while t < 30.0 {
      if t == 25.0 {
        TandemVmSetStr("driver", "2");
      }
      TandemVmSetTime(t);
      TandemPuppetDriving.WatchLost(system, puppet, entities, false);
      TandemPuppetDriving.OnFoot(system, puppet, entities, false);
      t += 0.25;
    }
    TandemVmEqualInt(TandemVmGetInt("attached"), 1, "handed over once it is over");
    TandemVmAssert(puppet.controlled && puppet.lostAt == 0.0, "ours again");
    TandemVmAssert(ArraySize(system.VmTestRebuilds()) == 0, "no new body");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "nothing degraded");
    TandemVmSetInt("idle gives way", 0);
    TandemVmSetStr("driver", "");
  }

  // Up elsewhere after a boss's grab (boss-grab-owner, 2026-12-27: teleported,
  // its body stood frozen for 10 s): a new body, asked for once; still down, or
  // never in one, it is teleported.
  public static func TestUpAfterAGrabGetsANewBody() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    system.Visibility();
    let body = VmScene.Npc(9101ul, t"Character.TandemPuppet", new Vector4(0.0, 40.0, 0.0, 1.0));
    let puppet = system.VmTestPuppet(5u, body);
    VmSession.At(5u, new Vector4(0.0, 5.0, 0.0, 1.0));
    TandemVmSetNative(body, "teleports", ToVariant(0));
    TandemVmSetInt("life:5", 2);
    system.NotePaired(5u);
    TandemPuppetDriving.SnapPuppet(system, puppet);
    TandemVmAssert(FromVariant<Int32>(TandemVmNative(body, "teleports")) == 1, "still down: teleported");
    TandemVmSetInt("life:5", 0);
    TandemPuppetDriving.SnapPuppet(system, puppet);
    TandemVmAssert(FromVariant<Int32>(TandemVmNative(body, "teleports")) == 1, "up: not teleported");
    TandemVmAssert(ArrayContains(system.VmTestRebuilds(), 5u), "a new body");
    TandemPuppetDriving.SnapPuppet(system, puppet);
    TandemVmAssert(FromVariant<Int32>(TandemVmNative(body, "teleports")) == 2, "once");
  }

  // The reaction over just as a new body is asked for, the idle controller on it
  // (traffic-hack, 2026-12-27): ours taken, no new body.
  public static func TestReactionOverAtTheLast() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    VmScene.Player(9104ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let body = VmScene.Npc(9101ul, t"Character.TandemPuppet", new Vector4(0.0, 5.0, 0.0, 1.0));
    let puppet = system.VmTestPuppet(5u, body);
    puppet.controlled = true;
    let entities = GameInstance.GetDynamicEntitySystem();
    TandemVmSetInt("fallbacks", 0);
    TandemVmSetInt("idle gives way", 1);
    TandemVmSetStr("driver", "3");
    let t = 20.0;
    while t < 34.0 {
      if puppet.footAgain > 0.0 && Equals(TandemVmGetStr("driver"), "3") {
        TandemVmSetStr("driver", "2");
      }
      TandemVmSetTime(t);
      TandemPuppetDriving.WatchLost(system, puppet, entities, false);
      TandemPuppetDriving.OnFoot(system, puppet, entities, false);
      t += 0.25;
    }
    TandemVmAssert(ArraySize(system.VmTestRebuilds()) == 0, "no new body");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "nothing said");
    TandemVmAssert(puppet.controlled && puppet.footAt == 0.0, "ours, and no longer watched");
    TandemVmSetInt("idle gives way", 0);
    TandemVmSetStr("driver", "");
  }

  // Its ragdoll off, and off again when the game turns it on; not in the middle
  // of one.
  public static func TestAPartnersBodyNeverRagdolls() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    let body = VmScene.Npc(9101ul, t"Character.TandemPuppet", new Vector4(0.0, 5.0, 0.0, 1.0));
    let puppet = system.VmTestPuppet(5u, body);
    let entities = GameInstance.GetDynamicEntitySystem();
    TandemVmSetInt("ragdoll", 2);
    TandemPuppetDriving.KeepBody(system, puppet, entities, false);
    TandemVmEqualInt(TandemVmGetInt("ragdoll"), 1, "off");
    TandemVmSetInt("ragdoll", 2);
    TandemPuppetDriving.KeepBody(system, puppet, entities, false);
    TandemVmEqualInt(TandemVmGetInt("ragdoll"), 1, "off again");
    TandemVmSetInt("ragdoll", 2);
    body.m_isRagdolling = true;
    TandemPuppetDriving.KeepBody(system, puppet, entities, false);
    TandemVmEqualInt(TandemVmGetInt("ragdoll"), 2, "in one: let end");
    body.m_isRagdolling = false;
    TandemVmSetInt("ragdoll", 0);
  }

  // Dead to our game (a boss's finisher), which turns its ragdoll on and arms it: off
  // again, none armed; an NPC's stays the game's.
  public static func TestDeadToOurGameItNeverRagdolls() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    let body = new VmDeadNpc();
    TandemVmPlace(body, EntityID.FromHash(9101ul), new Vector4(0.0, 5.0, 0.0, 1.0), 0.0);
    let puppet = system.VmTestPuppet(5u, body);
    let entities = GameInstance.GetDynamicEntitySystem();
    TandemVmSetInt("ragdoll", 2);
    TandemPuppetDriving.KeepBody(system, puppet, entities, false);
    TandemVmEqualInt(TandemVmGetInt("ragdoll"), 1, "off, dead or not");
    TandemVmSetStr("logAll", "");
    body.VmTestDies();
    TandemVmAssert(StrContains(TandemVmGetStr("logAll"), "no ragdoll of the game's armed"), "none armed");
    TandemVmSetInt("ragdoll", 0);
  }

  // The idle one back on it at once after that: handed over no second time, a new
  // body, said.
  public static func TestTheIdleOneBackAgain() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    VmScene.Player(9104ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let body = VmScene.Npc(9101ul, t"Character.TandemPuppet", new Vector4(0.0, 5.0, 0.0, 1.0));
    let puppet = system.VmTestPuppet(5u, body);
    puppet.controlled = true;
    let entities = GameInstance.GetDynamicEntitySystem();
    TandemVmSetInt("fallbacks", 0);
    TandemVmSetInt("attached", 0);
    TandemVmSetInt("idle gives way", 1);
    TandemVmSetStr("driver", "3");
    let t = 20.0;
    while t < 40.0 && ArraySize(system.VmTestRebuilds()) == 0 {
      if puppet.footAgain > 0.0 {
        TandemVmSetStr("driver", "2");
      }
      TandemVmSetTime(t);
      TandemPuppetDriving.WatchLost(system, puppet, entities, false);
      TandemPuppetDriving.OnFoot(system, puppet, entities, false);
      t += 0.25;
    }
    TandemVmAssert(ArrayContains(system.VmTestRebuilds(), 5u), "a new body in the end");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "said once");
    TandemVmEqualInt(TandemVmGetInt("attached"), 2, "at first, and once for the idle one");
    TandemVmSetInt("idle gives way", 0);
    TandemVmSetStr("driver", "");
  }

  // The probe of pair-blast-partner: how far a body went and came back, whose it was.
  public static func TestTouchProbeSaysHowFarItWent() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    VmScene.Player(9104ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let body = VmScene.Npc(9101ul, t"Character.TandemPuppet", new Vector4(0.0, 5.0, 0.0, 1.0));
    system.Puppet(5u, body);
    TandemVmSetTime(10.0);
    TandemTouchProbe.Command(system, "touch probe 2 puppet 0");
    let probe = system.m_touchProbe;
    TandemVmAssert(IsDefined(probe) && !probe.Tick(), "watching");
    TandemVmPlace(body, body.GetEntityID(), new Vector4(3.0, 5.0, 0.0, 1.0), 0.0);
    TandemVmSetStr("driver", "3");
    TandemVmSetTime(11.0);
    TandemVmAssert(!probe.Tick(), "still");
    TandemVmPlace(body, body.GetEntityID(), new Vector4(1.0, 5.0, 0.0, 1.0), 0.0);
    TandemVmSetStr("driver", "");
    TandemVmSetTime(12.1);
    TandemVmAssert(probe.Tick(), "over");
    TandemVmAssert(StrContains(TandemVmGetStr("log"), "body moved 3.00 m at most, 1.00 at the end"), TandemVmGetStr("log"));
    TandemVmAssert(StrContains(TandemVmGetStr("log"), "ours in 2 of 3 looks"), "whose it was");
  }

  // The idle controller on it and ours still not taken: not forgotten.
  public static func TestIdleAndRefusedIsStillWatched() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    VmScene.Player(9104ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let body = VmScene.Npc(9101ul, t"Character.TandemPuppet", new Vector4(0.0, 5.0, 0.0, 1.0));
    let puppet = system.VmTestPuppet(5u, body);
    puppet.controlled = true;
    let entities = GameInstance.GetDynamicEntitySystem();
    TandemVmSetInt("fallbacks", 0);
    TandemVmSetStr("driver", "2");
    let t = 20.0;
    while t < 26.0 {
      TandemVmSetTime(t);
      TandemPuppetDriving.WatchLost(system, puppet, entities, false);
      TandemPuppetDriving.OnFoot(system, puppet, entities, false);
      t += 0.25;
    }
    TandemVmAssert(ArrayContains(system.VmTestRebuilds(), 5u), "a new body in the end");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "said once");
    TandemVmSetStr("driver", "");
  }

  // A hit's reaction took our controller off a partner's body, no seat in it
  // (soak-guest, 2026-12-26: frozen for minutes): seen, handed over again,
  // then a new body; one whose reaction ends in time is left alone.
  public static func TestLostToAHitGetsItsBodyBack() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    VmScene.Player(9104ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let body = VmScene.Npc(9101ul, t"Character.TandemPuppet", new Vector4(0.0, 5.0, 0.0, 1.0));
    let puppet = system.VmTestPuppet(5u, body);
    puppet.controlled = true;
    let entities = GameInstance.GetDynamicEntitySystem();
    TandemVmSetInt("attached", 0);
    TandemVmSetInt("fallbacks", 0);
    TandemVmSetStr("driver", "3");
    TandemVmSetTime(10.0);
    TandemPuppetDriving.WatchLost(system, puppet, entities, false);
    TandemPuppetDriving.OnFoot(system, puppet, entities, false);
    TandemVmAssert(puppet.lostAt == 10.0, "seen");
    TandemVmSetStr("driver", "");
    TandemVmSetTime(12.0);
    TandemPuppetDriving.WatchLost(system, puppet, entities, false);
    TandemPuppetDriving.OnFoot(system, puppet, entities, false);
    TandemVmAssert(puppet.lostAt == 0.0 && puppet.footAt == 0.0, "back by itself: nothing done");
    TandemVmEqualInt(TandemVmGetInt("attached"), 0, "nor handed over");
    TandemVmSetStr("driver", "3");
    let t = 20.0;
    while t < 31.0 {
      TandemVmSetTime(t);
      TandemPuppetDriving.WatchLost(system, puppet, entities, false);
    TandemPuppetDriving.OnFoot(system, puppet, entities, false);
      t += 0.25;
    }
    TandemVmEqualInt(TandemVmGetInt("attached"), 1, "handed over again");
    TandemVmAssert(ArrayContains(system.VmTestRebuilds(), 5u), "refused: a new body");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "said once");
    TandemVmSetStr("driver", "");
  }

  // Ours on its body: said once it has been for a while; mounted again or
  // seated by its player's word meanwhile, not yet.
  public static func TestStandsOnFootOnceOursMovesIt() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    VmScene.Player(9104ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let body = VmScene.Npc(9101ul, t"Character.TandemPuppet", new Vector4(0.0, 5.0, 0.0, 1.0));
    let puppet = system.VmTestPuppet(5u, body);
    let entities = GameInstance.GetDynamicEntitySystem();
    puppet.footAt = 10.0;
    puppet.wantsSeat = true;
    TandemVmSetTime(13.0);
    TandemPuppetDriving.OnFoot(system, puppet, entities, false);
    TandemVmAssert(puppet.footAt == 13.0, "a seat wanted: from the start");
    puppet.wantsSeat = false;
    TandemVmSetTime(15.0);
    TandemPuppetDriving.OnFoot(system, puppet, entities, false);
    TandemVmAssert(puppet.footAt == 13.0, "not yet");
    TandemVmSetTime(15.6);
    TandemPuppetDriving.OnFoot(system, puppet, entities, false);
    TandemVmEqualStr(TandemVmGetStr("log"), "player 5: stands on foot, our controller on its body", "said");
    TandemVmAssert(puppet.footAt == 0.0, "watched no more");
  }

  // Our V on the puppet's spot: its collider off, said once; on again once
  // our V is 2.5 m away (players.md, "Two Vs on one spot").
  public static func TestColliderOffWhileTouching() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    let body = VmScene.Npc(9103ul, t"Character.TandemPuppet", new Vector4(0.0, 5.0, 0.0, 1.0));
    let ours = VmScene.Player(9104ul, new Vector4(0.0, 4.5, 0.2, 1.0));
    let puppet = system.VmTestPuppet(7u, body);
    TandemVmSetTime(1.0);
    system.VmTestDrive();
    TandemVmAssert(puppet.colliderOff, "touching: off");
    TandemVmEqualStr(TandemVmGetStr("collider"), "off", "switched off");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("log"), "player 7: its collider off (our V 0.5"), "said");
    TandemVmSetStr("log", "");
    TandemVmPlace(ours, EntityID.FromHash(9104ul), new Vector4(0.0, 3.0, 0.0, 1.0), 0.0);
    system.VmTestDrive();
    TandemVmAssert(puppet.colliderOff, "2 m apart: still off");
    TandemVmEqualStr(TandemVmGetStr("log"), "", "nothing said");
    TandemVmPlace(ours, EntityID.FromHash(9104ul), new Vector4(0.0, 0.0, 0.0, 1.0), 0.0);
    system.VmTestDrive();
    TandemVmAssert(!puppet.colliderOff, "5 m apart: on again");
    TandemVmEqualStr(TandemVmGetStr("collider"), "on", "switched on");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("log"), "player 7: its collider on again (our V 5"), "said");
  }

  // Its player's look changed (a mirror's hair): the plugin refuses the new
  // keys on a body that wears others (the engine would add them: both
  // worn), and the puppet is built again; the same look, or a first one, is
  // dressed in place.
  public static func TestAChangedLookBuildsItsBodyAgain() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    let body = VmScene.Npc(9105ul, t"Character.TandemPuppet", new Vector4(0.0, 5.0, 0.0, 1.0));
    let puppet = system.VmTestPuppet(8u, body);
    TandemVmSetTime(1.0);
    system.VmTestDrive();
    TandemVmEqualInt(TandemVmGetInt("looksAsked"), 0, "no change: no look asked");
    // A look of theirs on a body that wears it: kept (0 keys scheduled).
    TandemVmSetInt("lookChanges", 1);
    TandemVmSetInt("lookKeys", 0);
    system.VmTestDrive();
    TandemVmEqualInt(TandemVmGetInt("looksAsked"), 1, "the change: its look asked once");
    TandemVmEqualInt(puppet.appearanceChanges, 1, "the change taken");
    let rebuilds = system.VmTestRebuilds();
    TandemVmEqualInt(ArraySize(rebuilds), 0, "what it wears already: no new body");
    TandemVmEqualStr(TandemVmGetStr("log"), "player 8: their look (0 keys scheduled, 0 clothes)", "said");
    // Its pieces still load: asked again each tick until they have, once.
    TandemVmSetInt("lookChanges", 2);
    TandemVmSetInt("lookKeys", -3);
    system.VmTestDrive();
    system.VmTestDrive();
    TandemVmEqualInt(TandemVmGetInt("looksAsked"), 3, "asked again on the next tick");
    TandemVmSetInt("lookKeys", 0);
    system.VmTestDrive();
    system.VmTestDrive();
    TandemVmEqualInt(TandemVmGetInt("looksAsked"), 4, "taken: not asked again");
    TandemVmSetInt("looksAsked", 1);
    // Other keys: nothing scheduled, a new body asked for, once.
    TandemVmSetInt("lookChanges", 3);
    TandemVmSetInt("lookKeys", -2);
    system.VmTestDrive();
    rebuilds = system.VmTestRebuilds();
    TandemVmAssert(ArraySize(rebuilds) == 1 && rebuilds[0] == 8u, "another look: its body built again");
    TandemVmEqualStr(TandemVmGetStr("log"), "player 8: their look changed: its body built again for it", "said");
    system.VmTestDrive();
    TandemVmEqualInt(TandemVmGetInt("looksAsked"), 2, "not asked again for the same change");
    rebuilds = system.VmTestRebuilds();
    TandemVmEqualInt(ArraySize(rebuilds), 1, "asked for once");
  }

  // A new body, its look put on this tick, its clothes on their way.
  private static func Undressed(again: Bool) -> ref<TandemPuppet> {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    let body = VmScene.Npc(9106ul, t"Character.TandemPuppet", new Vector4(0.0, 5.0, 0.0, 1.0));
    let puppet = system.VmTestPuppet(9u, body);
    puppet.bodyOn = false;
    puppet.lookRetryAt = 1000.0;
    puppet.again = again;
    TandemVmSetInt("fallbacks", 0);
    TandemVmSetInt("clothesLate", 1);
    TandemVmSetInt("lookChanges", 1);
    TandemVmSetInt("lookKeys", 15);
    TandemVmSetTime(10.0);
    system.VmTestDrive();
    TandemVmAssert(puppet.undressed, "its look put on: hidden");
    TandemVmEqualStr(TandemVmTestPuppets.Seen(system), "+9 undressed", "by the visibility's own way");
    return puppet;
  }

  private static func Seen(system: ref<VmTandemSystem>) -> String {
    let log = (system.Visibility() as VmVisibility).vmLog;
    return ArraySize(log) > 0 ? log[ArraySize(log) - 1] : "";
  }

  private static func DriveAt(time: Float) -> ref<VmTandemSystem> {
    let system = TandemVmGet("system:TandemSystem") as VmTandemSystem;
    TandemVmSetTime(time);
    system.VmTestDrive();
    return system;
  }

  // A partner is never seen before its clothes are on (F92), and once.
  public static func TestANewBodyIsSeenDressed() -> Void {
    let puppet = TandemVmTestPuppets.Undressed(false);
    let system = TandemVmTestPuppets.DriveAt(10.5);
    TandemVmAssert(puppet.undressed, "its clothes on their way: hidden still");
    TandemVmSetInt("clothesLate", 0);
    TandemVmTestPuppets.DriveAt(10.6);
    TandemVmAssert(!puppet.undressed, "dressed: shown");
    TandemVmEqualStr(TandemVmTestPuppets.Seen(system), "-9 undressed", "its hide lifted");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "nothing lesser");
    // Other clothes later: changed in sight.
    TandemVmSetInt("clothesLate", 1);
    TandemVmSetInt("lookChanges", 2);
    TandemVmSetInt("lookKeys", 0);
    TandemVmTestPuppets.DriveAt(20.0);
    TandemVmAssert(!puppet.undressed, "a change of clothes hides nobody");
  }

  // Its clothes never come: shown all the same, and said; a body built again
  // sooner.
  public static func TestNoPartnerStaysUnseen() -> Void {
    let puppet = TandemVmTestPuppets.Undressed(false);
    TandemVmTestPuppets.DriveAt(12.9);
    TandemVmAssert(puppet.undressed, "under three seconds");
    TandemVmTestPuppets.DriveAt(13.1);
    TandemVmAssert(!puppet.undressed, "three seconds: as it is");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "said");
    puppet = TandemVmTestPuppets.Undressed(true);
    TandemVmTestPuppets.DriveAt(11.4);
    TandemVmAssert(puppet.undressed, "built again: under a second and a half");
    TandemVmTestPuppets.DriveAt(11.6);
    TandemVmAssert(!puppet.undressed, "a second and a half");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "said");
  }

  // Its player's face goes on with the look, once; a mirror's change of it
  // alone in place; a body that cannot take it keeps the default one, said.
  public static func TestAPartnerHasItsOwnFace() -> Void {
    VmGarmentRecord.Make(t"Items.VmTee", t"AttachmentSlots.Chest");
    TandemVmSetInt("shape", 1);
    let puppet = TandemVmTestPuppets.Undressed(false);
    TandemVmSetInt("clothesLate", 0);
    let system = TandemVmTestPuppets.DriveAt(10.6);
    TandemVmEqualStr(TandemVmGetStr("morph"), "eyes=h011@1", "their eyes");
    TandemVmEqualInt(TandemVmGetInt("chest covered"), 0, "a bare chest");
    TandemVmSetStr("morph", "");
    TandemVmSetInt("lookChanges", 2);
    TandemVmSetInt("lookKeys", 0);
    system.VmTestDrive();
    TandemVmEqualStr(TandemVmGetStr("morph"), "", "the same look again: not asked twice");
    TandemVmSetInt("shape", 2);
    TandemVmSetInt("lookChanges", 3);
    system.VmTestDrive();
    TandemVmEqualStr(TandemVmGetStr("morph"), "eyes=None@1", "a mirror: the default eyes again");
    TandemVmSet("GetTransactionSystem", new VmHands());
    TandemVmSetInt("tee", 1);
    TandemVmSetInt("lookChanges", 5);
    system.VmTestDrive();
    TandemVmEqualInt(TandemVmGetInt("chest covered"), 1, "asked with the clothes it is about to wear");
    TandemVmSetInt("tee", 0);
    TandemVmAssert(!puppet.undressed, "in sight");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "nothing lesser");
    TandemVmSetInt("no morphs", 1);
    TandemVmSetInt("shape", 1);
    TandemVmSetInt("lookChanges", 6);
    system.VmTestDrive();
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "the default face, said");
    TandemVmSetInt("no morphs", 0);
    TandemVmSetInt("shape", 0);
  }

  // Our nudity setting changed in play: a partner is dressed again by it at
  // once, not at the next change of their own clothes.
  public static func TestAPartnerFollowsOurNuditySetting() -> Void {
    TandemVmTestPuppets.Undressed(false);
    TandemVmSetInt("clothesLate", 0);
    let system = TandemVmTestPuppets.DriveAt(10.6);
    TandemVmSetInt("lookKeys", 0);
    TandemVmSetInt("looksAsked", 0);
    system.VmFollowNudity(1);
    system.VmFollowNudity(1);
    TandemVmEqualInt(TandemVmGetInt("looksAsked"), 0, "as they were dressed: left alone");
    system.VmFollowNudity(2);
    TandemVmEqualInt(TandemVmGetInt("looksAsked"), 1, "hidden now: dressed again");
    system.VmFollowNudity(2);
    TandemVmEqualInt(TandemVmGetInt("looksAsked"), 1, "once");
  }

  // Her feet: flat bare, raised in shoes, never both; asked again while the
  // last change is not done, and once.
  public static func TestAPartnersFeetFollowItsShoes() -> Void {
    VmGarmentRecord.Make(t"Items.VmShoes", t"AttachmentSlots.Feet");
    TandemVmSetStr("feet", "");
    TandemVmSetInt("feet busy", 0);
    TandemVmTestPuppets.Undressed(false);
    TandemVmSet("GetTransactionSystem", new VmHands());
    TandemVmSetInt("clothesLate", 0);
    let system = TandemVmTestPuppets.DriveAt(10.6);
    system.VmTestDrive();
    TandemVmEqualStr(TandemVmGetStr("feet"), "bare ", "barefoot, asked once");
    TandemVmSetInt("shoes", 1);
    TandemVmSetInt("lookKeys", 0);
    TandemVmSetInt("lookChanges", 2);
    TandemVmSetInt("feet busy", 1);
    system.VmTestDrive();
    TandemVmEqualStr(TandemVmGetStr("feet"), "bare ", "the last change not done");
    system.VmTestDrive();
    system.VmTestDrive();
    TandemVmEqualStr(TandemVmGetStr("feet"), "bare shoes ", "in shoes, asked once");
    TandemVmSetInt("shoes", 0);
    TandemVmSetInt("lookChanges", 3);
    system.VmTestDrive();
    TandemVmEqualStr(TandemVmGetStr("feet"), "bare shoes bare ", "her shoes off");
  }

  // Seated, or in a fight: seen at once.
  public static func TestAPartnerThatMattersIsSeenAtOnce() -> Void {
    let puppet = TandemVmTestPuppets.Undressed(false);
    puppet.wantsSeat = true;
    puppet.seatRetryAt = 1000.0;
    TandemVmTestPuppets.DriveAt(10.1);
    TandemVmAssert(!puppet.undressed, "getting in a car: shown");
    puppet = TandemVmTestPuppets.Undressed(false);
    let system = TandemVmGet("system:TandemSystem") as VmTandemSystem;
    TandemDressing.Needed(system, 8u);
    TandemVmAssert(puppet.undressed, "another's fight");
    TandemDressing.Needed(system, 9u);
    TandemVmAssert(!puppet.undressed, "hit, or firing: shown");
    TandemVmEqualStr(TandemVmTestPuppets.Seen(system), "-9 undressed", "its hide lifted");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "nothing lesser");
  }

  // Its name, marker and sounds stay while its clothes come (they ask
  // IsHidden); another reason beside it counts as ever.
  public static func TestAPartnerBeingDressedIsThere() -> Void {
    VmScene.Reset();
    let system = new VmDressedSystem();
    TandemVmSet("system:TandemSystem", system);
    system.vmReal = new TandemVisibility();
    let game = GetGameInstance();
    TandemVisibility.Hide(game, 9u, n"undressed", 0.0);
    TandemVmAssert(IsDefined(system.vmReal.Find(9u)), "its body hidden");
    TandemVmAssert(!TandemVisibility.IsHidden(game, 9u), "it is there for all that");
    TandemVisibility.Hide(game, 9u, n"elsewhere", 0.0);
    TandemVmAssert(TandemVisibility.IsHidden(game, 9u), "in another world: not");
    TandemVisibility.Show(game, 9u, n"undressed", 0.0);
    TandemVmAssert(TandemVisibility.IsHidden(game, 9u), "dressed there: still not");
  }

  // Its player's seat changed, to none: on foot, the no-seat hide lifted.
  public static func TestReseatOnFoot() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    let body = VmScene.Npc(9102ul, t"Character.TandemPuppet", new Vector4(0.0, 5.0, 0.0, 1.0));
    let puppet = system.VmTestPuppet(6u, body);
    TandemVmSetTime(1.0);
    system.VmTestDrive();
    TandemVmEqualInt(puppet.seatChanges, 0, "no change: no reseat");
    TandemVmSetInt("seatChanges", 1);
    system.VmTestDrive();
    TandemVmEqualInt(puppet.seatChanges, 1, "the change taken");
    TandemVmAssert(StrContains(TandemVmGetStr("logAll"), "player 6: on foot"), "on foot, said");
    TandemVmAssert(!puppet.wantsSeat, "no seat wanted");
    let shown = (system.Visibility() as VmVisibility).vmLog;
    TandemVmAssert(ArrayContains(shown, "-6 noseat"), "the no-seat hide lifted");
  }
}

// The puppets' visibility as it is.
public class VmDressedSystem extends TandemSystem {
  public let vmReal: ref<TandemVisibility>;

  public func Visibility() -> ref<TandemVisibility> {
    return this.vmReal;
  }

  public func PuppetOf(player: Uint32) -> ref<GameObject> {
    return null;
  }
}

// When a garment is drawn is the engine's: with "clothesLate", not yet.
@wrapMethod(TandemDressing)
public static func On(body: ref<GameObject>, worn: array<TweakDBID>) -> Bool {
  return TandemVmGetInt("clothesLate") == 0 && wrappedMethod(body, worn);
}

@addMethod(TandemSystem)
public func VmFollowNudity(nudity: Int32) -> Void {
  this.FollowNudity(nudity);
}

// A body's ragdoll component ("ragdoll": 0 as the scene has it, 1 off, 2 on).
@wrapMethod(NPCPuppet)
public func TandemRagdollOn() -> Bool {
  return TandemVmGetInt("ragdoll") == 0 ? wrappedMethod() : TandemVmGetInt("ragdoll") == 2;
}

@wrapMethod(NPCPuppet)
public final func SetDisableRagdoll(disableRagdoll: Bool, opt force: Bool, opt leaveRagdollEnabled: Bool) -> Void {
  if TandemVmGetInt("ragdoll") == 0 {
    wrappedMethod(disableRagdoll, force, leaveRagdollEnabled);
  } else {
    TandemVmSetInt("ragdoll", disableRagdoll ? 1 : 2);
  }
}

public class VmDeadNpc extends VmNpc {
  public const func IsDead() -> Bool {
    return true;
  }

  public func VmTestDies() -> Void {
    this.HandleRagdollOnDeath(true);
  }
}
