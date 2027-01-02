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
  // TandemVmSetInt("started", 1): a session runs, or a join does.
  public static func TandemNative_IsStarted() -> Bool {
    return TandemVmGetInt("started") != 0;
  }

  public static func TandemNative_Log(text: String) -> Void {
    TandemVmSetInt("logs", TandemVmGetInt("logs") + 1);
    TandemVmSetStr("log", text);
    let all = TandemVmGetStr("logAll");
    TandemVmSetStr("logAll", all + (StrLen(all) > 0 ? " | " : "") + text);
  }

  public static func TandemNative_LogDebug(text: String) -> Void {}

  // The frame cost's marks and counts (plugin/src/perf.hpp): nothing to time.
  public static func TandemNative_PerfMark(section: Int32) -> Void {}
  public static func TandemNative_PerfNote(note: Int32, value: Int32) -> Void {}
  // The tick's clock for a frame's budget: TandemVmSetInt("tick us", N),
  // advanced by "tick step" at each reading.
  public static func TandemNative_PerfTickUs() -> Float {
    let us = TandemVmGetInt("tick us");
    TandemVmSetInt("tick us", us + TandemVmGetInt("tick step"));
    return Cast<Float>(us);
  }

  // Every notice waits for the line, which hands out none: the tests read the log.
  public static func TandemNoticeLine_Push(key: String, text: String, about: String, seconds: Float, level: Int32) -> Int32 {
    return 3;
  }

  public static func TandemNoticeLine_Idle() -> Bool {
    return true;
  }

  public static func TandemNoticeLine_End(family: String) -> Void {}

  // The signs at the top, as steady as what they are asked.
  public static func TandemNoticeLine_UnseenSign(on: Bool) -> Bool {
    return on;
  }

  public static func TandemNoticeLine_WatchedSign(on: Bool) -> Bool {
    return on;
  }

  public static func TandemNoticeLine_CardDue(key: String) -> Bool {
    return true;
  }

  public static func TandemNoticeLine_EndSigns() -> Void {}

  public static func TandemNoticeLine_Next(holds: Int32) -> TandemNoticeNext {
    let none: TandemNoticeNext;
    return none;
  }

  public static func TandemNoticeLine_Clear() -> Void {}
}

public class VmBase {
  public func Name() -> String {
    return "base";
  }

  public func Call() -> String {
    return this.Name();
  }
}

public class VmDerived extends VmBase {
  public func Name() -> String {
    return "derived";
  }
}

// The VM's semantics on what our code uses (a regression check of the VM).
public class TandemVmTestLanguage {
  public static func TestVirtualCalls() -> Void {
    let base: ref<VmBase> = new VmDerived();
    TandemVmEqualStr(base.Name(), "derived", "a subclass's override, called through its base");
    TandemVmEqualStr(base.Call(), "derived", "and from the base's own method");
    TandemVmEqualStr(new VmBase().Name(), "base", "the base's own");
  }

  // A declared local starts at what scc gives it, a struct's field at its
  // type's default. scc gives a declared TweakDBID the bundle's TweakDBID
  // constant #0, a perk's record: AGENTS.md's rule (`TDBID.None()` where it
  // is declared) is why.
  public static func TestDefaults() -> Void {
    let s: String;
    let n: CName;
    let id: TweakDBID; // as scc compiles it, on purpose
    let none = TDBID.None();
    let host: TandemPlayer;
    TandemVmEqualStr(s, "", "a String: empty");
    TandemVmAssert(Equals(n, n"None"), "a CName: None");
    TandemVmEqualStr(TDBID.ToStringDEBUG(id), "NewPerks.Intelligence_Left_Milestone_2.preventInQueueAgain", "a TweakDBID declared bare: the bundle's #0");
    TandemVmAssert(!TDBID.IsValid(none), "TDBID.None(): none");
    TandemVmEqualInt(StrLen(host.name), 0, "a struct's String field: empty");
  }

  // Value types and their natives (redscript-vm values.rs).
  public static func TestValueTypes() -> Void {
    let a = new Vector4(3.0, 4.0, 0.0, 1.0);
    let b = new Vector4(0.0, 0.0, 0.0, 1.0);
    TandemVmAssert(Vector4.Distance(a, b) == 5.0, "Distance");
    TandemVmAssert(Vector4.Length(a - b) == 5.0, "Subtract, Length");
    let half = a * 0.5;
    TandemVmAssert(half.X == 1.5 && half.Y == 2.0, "Multiply by a Float");
    let n = Vector4.Normalize(a);
    TandemVmAssert(AbsF(n.X - 0.6) < 0.0001 && AbsF(n.Y - 0.8) < 0.0001, "Normalize");
    let facing = new EulerAngles();
    facing.Yaw = 90.0;
    let forward = EulerAngles.GetForward(facing);
    TandemVmAssert(AbsF(forward.X + 1.0) < 0.0001 && AbsF(forward.Y) < 0.0001, "yaw 90: forward is -X (yaw 0 faces +Y, as core's)");
    let q = EulerAngles.ToQuat(facing);
    let back = Quaternion.ToEulerAngles(q);
    TandemVmAssert(AbsF(back.Yaw - 90.0) < 0.001, "ToQuat, ToEulerAngles round trip");
    let turned = q * new Vector4(0.0, 1.0, 0.0, 0.0);
    TandemVmAssert(AbsF(turned.X + 1.0) < 0.0001, "Quaternion * Vector4");
    let id = EntityID.FromHash(77ul);
    TandemVmAssert(EntityID.IsDefined(id) && !EntityID.IsDefined(EntityID.FromHash(0ul)), "EntityID.IsDefined");
    TandemVmEqualStr(EntityID.ToDebugStringDecimal(id), "77", "ToDebugStringDecimal");
    TandemVmAssert(id == EntityID.FromHash(77ul) && id != EntityID.FromHash(78ul), "EntityID ==");
    let item = ItemID.FromTDBID(t"Items.Preset_Overture_Default");
    TandemVmAssert(ItemID.IsValid(item) && ItemID.GetTDBID(item) == t"Items.Preset_Overture_Default", "ItemID");
    let time = GameTime.MakeGameTime(1, 2, 3, 4);
    TandemVmEqualInt(GameTime.Hours(time), 2, "GameTime.Hours");
    TandemVmEqualInt(GameTime.GetSeconds(time), 93784, "GameTime.GetSeconds");
    let at = EngineTime.FromFloat(2.5);
    TandemVmAssert(EngineTime.ToFloat(at) == 2.5, "EngineTime");
    let wp: WorldPosition;
    WorldPosition.SetVector4(wp, new Vector4(1.5, -2.0, 3.25, 1.0));
    let v = WorldPosition.ToVector4(wp);
    TandemVmAssert(v.X == 1.5 && v.Y == -2.0 && v.Z == 3.25, "WorldPosition, set in place by its native");
    TandemVmEqualStr(StrAfterFirst("bosses: proxy", ": "), "proxy", "StrAfterFirst");
  }

  // The engine's defaults over the scene: DynamicEntitySystem by id and tag,
  // the clocks, Teleport, an object's record.
  public static func TestSceneSystems() -> Void {
    VmScene.Reset();
    let npc = VmScene.Npc(601ul, t"Character.Test", new Vector4(0.0, 0.0, 0.0, 1.0));
    let des = GameInstance.GetDynamicEntitySystem();
    TandemVmAssert(des.GetEntity(EntityID.FromHash(601ul)) == npc && des.IsManaged(EntityID.FromHash(601ul)), "GetEntity, IsManaged");
    TandemVmAssert(!des.IsPopulated(n"Tandem.Puppet"), "no tag yet");
    TandemVmTag(npc, n"Tandem.Puppet");
    let ids = des.GetTaggedIDs(n"Tandem.Puppet");
    TandemVmAssert(ArraySize(ids) == 1 && ids[0] == EntityID.FromHash(601ul), "GetTaggedIDs");
    TandemVmAssert(EngineTime.ToFloat(GameInstance.GetEngineTime(GetGameInstance())) == 0.0, "the clock at 0");
    TandemVmSetTime(12.5);
    TandemVmAssert(EngineTime.ToFloat(GameInstance.GetSimTime(GetGameInstance())) == 12.5, "set");
    let facing: EulerAngles;
    facing.Yaw = 90.0;
    GameInstance.GetTeleportationFacility(GetGameInstance()).Teleport(npc, new Vector4(5.0, 6.0, 7.0, 1.0), facing);
    TandemVmAssert(npc.GetWorldPosition().X == 5.0 && AbsF(npc.GetWorldYaw() - 90.0) < 0.001, "teleported, facing its yaw");
    let car = VmScene.Car(602ul, t"Vehicle.Test", new Vector4(0.0, 0.0, 0.0, 1.0));
    let plain = new VehicleObject();
    TandemVmSetNative(plain, "record", ToVariant(t"Vehicle.Plain"));
    TandemVmAssert(plain.GetRecordID() == t"Vehicle.Plain" && car.GetRecordID() == t"Vehicle.Test", "a record as given, or a fake's");
  }

  // Inventories, attitude groups, appearances, the journal, ink widgets.
  public static func TestSceneThings() -> Void {
    VmScene.Reset();
    let game = GetGameInstance();
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let items = GameInstance.GetTransactionSystem(game);
    let gun = ItemID.FromTDBID(t"Items.Preset_Overture_Default");
    TandemVmAssert(!items.HasItem(player, gun), "nothing yet");
    items.GiveItem(player, gun, 2);
    items.GiveItem(player, gun, 1);
    TandemVmEqualInt(items.GetItemQuantity(player, gun), 3, "given twice: one stack");
    items.RemoveItem(player, gun, 1);
    TandemVmEqualInt(items.GetItemData(player, gun).GetQuantity(), 2, "taken one");
    let list: array<wref<gameItemData>>;
    items.GetItemList(player, list);
    TandemVmAssert(ArraySize(list) == 1 && list[0].GetID() == gun, "the list");
    items.RemoveItem(player, gun, 5);
    TandemVmAssert(!items.HasItem(player, gun), "all taken");

    let agent = new AttitudeAgent();
    agent.SetAttitudeGroup(n"player");
    TandemVmAssert(Equals(agent.GetAttitudeGroup(), n"player"), "an attitude group kept");
    player.ScheduleAppearanceChange(n"tandem_appearance");
    TandemVmAssert(Equals(player.GetCurrentAppearanceName(), n"tandem_appearance"), "an appearance kept");
    let entry = new VmJournalEntry();
    TandemVmSetNative(entry, "hash", ToVariant(77));
    TandemVmSet("journal:77", entry);
    let journal = GameInstance.GetJournalManager(game);
    TandemVmAssert(journal.GetEntry(77u) == entry && journal.GetEntryHash(entry) == 77, "a journal entry by hash");
    let widget = new inkText();
    TandemVmAssert(widget.IsVisible(), "a widget is visible");
    widget.SetVisible(false);
    widget.SetText("hello");
    TandemVmAssert(!widget.IsVisible() && Equals(widget.GetText(), "hello"), "what was set reads back");
  }

  // Input actions, attitudes between groups, time dilation.
  public static func TestSceneInputAndAttitudes() -> Void {
    VmScene.Reset();
    let game = GetGameInstance();
    let action = TandemVmAction(n"Choice1", gameinputActionType.BUTTON_PRESSED, 1.0);
    TandemVmAssert(ListenerAction.IsAction(action, n"Choice1") && !ListenerAction.IsAction(action, n"Choice2"), "IsAction");
    TandemVmAssert(ListenerAction.IsButtonJustPressed(action) && !ListenerAction.IsButtonJustReleased(action), "pressed");
    TandemVmAssert(ListenerAction.GetValue(action) == 1.0, "its value");
    let attitudes = GameInstance.GetAttitudeSystem(game);
    TandemVmAssert(Equals(attitudes.GetAttitudeRelation(n"player", n"gang"), EAIAttitude.AIA_Neutral), "neutral until set");
    attitudes.SetAttitudeRelation(n"player", n"gang", EAIAttitude.AIA_Hostile);
    TandemVmAssert(Equals(attitudes.GetAttitudeRelation(n"gang", n"player"), EAIAttitude.AIA_Hostile), "both ways");
    let a = new AttitudeAgent();
    let b = new AttitudeAgent();
    a.SetAttitudeGroup(n"player");
    b.SetAttitudeGroup(n"gang");
    TandemVmAssert(Equals(a.GetAttitudeTowards(b), EAIAttitude.AIA_Hostile), "an agent towards another: their groups'");
    let time = GameInstance.GetTimeSystem(game);
    TandemVmAssert(!time.IsTimeDilationActive(), "no dilation");
    time.SetTimeDilation(n"tandem", 0.5);
    TandemVmAssert(time.GetActiveTimeDilation() == 0.5, "set");
    time.UnsetTimeDilation(n"tandem");
    TandemVmAssert(time.GetActiveTimeDilation() == 1.0, "unset");
  }

  // The fake world (World.reds): what FindEntityByID and an entity's natives say.
  public static func TestScene() -> Void {
    VmScene.Reset();
    let npc = VmScene.Npc(501ul, t"Character.Test", new Vector4(1.0, 2.0, 3.0, 1.0));
    let found = GameInstance.FindEntityByID(GetGameInstance(), EntityID.FromHash(501ul)) as NPCPuppet;
    TandemVmAssert(found == npc, "FindEntityByID finds what was placed");
    TandemVmAssert(!IsDefined(GameInstance.FindEntityByID(GetGameInstance(), EntityID.FromHash(502ul))), "and nothing else");
    TandemVmAssert(npc.GetWorldPosition().Z == 3.0, "GetWorldPosition");
    TandemVmAssert(npc.GetRecordID() == t"Character.Test", "a fake's GetRecordID");
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    TandemVmAssert(GetPlayer(GetGameInstance()) == player, "GetPlayer");
    TandemVmAssert(!npc.IsDead(), "alive at 100%");
    VmScene.Pools().Set(npc.GetEntityID(), gamedataStatPoolType.Health, 0.0);
    TandemVmAssert(npc.IsDead(), "dead at 0");
    TandemVmRemove(npc);
    TandemVmAssert(!IsDefined(GameInstance.FindEntityByID(GetGameInstance(), EntityID.FromHash(501ul))), "removed");
    TandemVmEqualStr(NameToString(npc.GetClassName()), "VmNpc", "IScriptable.GetClassName");
    TandemVmAssert(npc.IsA(n"NPCPuppet") && !npc.IsA(n"PlayerPuppet"), "IScriptable.IsA");
  }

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
