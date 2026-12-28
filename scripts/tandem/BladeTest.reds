// (test) A V armed and trained to block, deflect and parry bullets with a
// blade (combat-coverage.md rows 90 and 91; scenario pair-blade-deflect):
//
//   test give RECORD      the item into our inventory, then drawn (a weapon)
//   test perk TYPE [N]    gamedataNewPerkType TYPE bought up to level N (1), the
//                         game's own way (PlayerDevelopmentData.BuyNewPerk,
//                         forced: no points spent, no prerequisite)
//   test stamina full     our V's stamina pool full
//   test blade report     what the deflect reads: the weapon in our right
//                         hand (a blade or not), the three perks' levels,
//                         stamina, the melee state (block, deflect), time
//                         dilation
//   test parts stretch N  every body's loose parts handed to the engine N at
//                         a time (the plugin's engine/partsguard.hpp; 0: as
//                         it is without this; the reset's too)
//   test arms RECORD      arm cyberware (Items.MantisBlades, Items.StrongArms,
//                         Items.NanoWires, Items.ProjectileLauncher) installed
//                         in the arms' slot, as a build installs it
//                         (EquipRequest), then drawn
//   test gadget RECORD    three of a grenade, on the gadget button (thrown by
//                         a hold and a release of it: throw-gadget.pilot)
//   test gadget ready RECORD  what the game made of them on the button, a
//                         moment later: the grenade in the bag of the same
//                         attack
//   test stat TYPE        gamedataStatType TYPE of our V one more, until the
//                         test reset (a perk's switch: CanMeleeLeap)
//   test effector RECORD  an effector on our V, as a perk's package puts it,
//                         until the test reset
//   test arms holster     our V's weapon put away (the arms' holstered look)
//   test arms report      the arms' slot, the weapon in our right hand and
//                         its item type, the melee state
//
// Solo or in a session; nothing here is saved (a test game never saves).

// The arms our V had before the tests' (NoteArms), until the test reset.
@addField(PlayerPuppet)
public let tandemTestArms: Bool;

@addField(PlayerPuppet)
public let tandemArmsBefore: ItemID;

@addField(PlayerPuppet)
public let tandemButtonBefore: ItemID;

// What `test stat` and `test effector` put on our V, until the test reset.
@addField(PlayerPuppet)
public let tandemTestStats: array<ref<gameStatModifierData>>;

// Whose each is: our V's, or its weapon's.
@addField(PlayerPuppet)
public let tandemTestStatsOn: array<EntityID>;

@addField(PlayerPuppet)
public let tandemTestEffectors: array<TweakDBID>;

public abstract class TandemBladeTest {
  // True: the command was one of ours (TandemSystem.RunCommand returns).
  public static func Command(game: GameInstance, command: String) -> Bool {
    let player = GetPlayer(game);
    if StrBeginsWith(command, "test give ") {
      TandemBladeTest.Give(game, player, StrAfterFirst(command, "test give "));
      return true;
    }
    if StrBeginsWith(command, "test perk ") {
      let rest = StrAfterFirst(command, "test perk ");
      let times = 1;
      if StrContains(rest, " ") {
        times = Max(StringToInt(StrAfterFirst(rest, " "), 1), 1);
        rest = StrBeforeFirst(rest, " ");
      }
      TandemBladeTest.Perk(player, rest, times);
      return true;
    }
    if Equals(command, "test stamina full") {
      if IsDefined(player) {
        GameInstance.GetStatPoolsSystem(game).RequestSettingStatPoolMaxValue(Cast<StatsObjectID>(player.GetEntityID()), gamedataStatPoolType.Stamina, null);
        TandemNative.Log("test stamina: full");
      }
      return true;
    }
    if Equals(command, "test blade report") {
      TandemNative.Log(s"test blade: \(TandemBladeTest.Report(game, player))");
      return true;
    }
    if StrBeginsWith(command, "test gadget ready ") {
      TandemBladeTest.GadgetReady(game, player, StrAfterFirst(command, "ready "));
      return true;
    }
    if StrBeginsWith(command, "test gadget ") {
      TandemBladeTest.Gadget(game, player, StrAfterFirst(command, "test gadget "));
      return true;
    }
    if StrBeginsWith(command, "test stat ") {
      TandemBladeTest.Stat(game, player, StrAfterFirst(command, "test stat "));
      return true;
    }
    if StrBeginsWith(command, "test effector ") {
      TandemBladeTest.Effector(game, player, StrAfterFirst(command, "test effector "));
      return true;
    }
    if TandemStyleTest.Command(game, command) {
      return true;
    }
    if StrBeginsWith(command, "test parts stretch ") {
      let most = StringToInt(StrAfterFirst(command, "test parts stretch "), 0);
      TandemNative.TestPartsStretch(most);
      TandemNative.Log(s"test parts: \(most) of a body's loose parts at a time (0: the guard's own number)");
      return true;
    }
    if StrBeginsWith(command, "test arms ") {
      TandemBladeTest.Arms(game, player, StrAfterFirst(command, "test arms "));
      return true;
    }
    return false;
  }

  // What our V wore on its arms, and what was on the gadget button, before the
  // first `test arms` since it came into this world.
  public static func NoteArms(player: ref<PlayerPuppet>, data: ref<EquipmentSystemPlayerData>) -> Void {
    if player.tandemTestArms || !IsDefined(data) {
      return;
    }
    player.tandemTestArms = true;
    player.tandemArmsBefore = TandemArms.Worn(data);
    player.tandemButtonBefore = data.GetItemIDFromHotkey(EHotkey.RB);
  }

  public static func ArmsReset(player: ref<PlayerPuppet>) -> Void {
    TandemBladeTest.StatsReset(player);
    TandemStyleTest.Back(player);
    TandemNative.TestPartsStretch(0);
    let equipment = GameInstance.GetScriptableSystemsContainer(player.GetGame()).Get(n"EquipmentSystem") as EquipmentSystem;
    TandemBladeTest.ArmsBack(player, equipment, EquipmentSystem.GetData(player));
  }

  // Our V's weapon put away, and what its left hand holds.
  private static func PutAway(player: ref<PlayerPuppet>, equipment: ref<EquipmentSystem>) -> Void {
    let away = new EquipmentSystemWeaponManipulationRequest();
    away.owner = player;
    away.requestType = EquipmentManipulationAction.UnequipWeapon;
    equipment.QueueRequest(away);
    // A launcher is the left hand's: put away by its own action (the game
    // drops it when that hand holds none).
    let left = new EquipmentSystemWeaponManipulationRequest();
    left.owner = player;
    left.requestType = EquipmentManipulationAction.UnequipLeftHandCyberware;
    equipment.QueueRequest(left);
  }

  // The test reset: the arms our V had before the tests' (none: bare), its
  // gadget button too. Not told of a V no `test arms` touched.
  public static func ArmsBack(player: ref<PlayerPuppet>, equipment: ref<EquipmentSystem>, data: ref<EquipmentSystemPlayerData>) -> Void {
    if !IsDefined(player) || !player.tandemTestArms || !IsDefined(equipment) || !IsDefined(data) {
      return;
    }
    player.tandemTestArms = false;
    let worn = TandemArms.Worn(data);
    let before = player.tandemArmsBefore;
    TandemBladeTest.PutAway(player, equipment);
    if ItemID.IsValid(before) {
      let own = new EquipRequest();
      own.owner = player;
      own.itemID = before;
      equipment.QueueRequest(own);
    } else if ItemID.IsValid(worn) {
      let off = new UnequipRequest();
      off.owner = player;
      off.areaType = gamedataEquipmentArea.ArmsCW;
      off.slotIndex = data.GetSlotIndex(worn, gamedataEquipmentArea.ArmsCW);
      off.force = true;
      equipment.QueueRequest(off);
    }
    if data.GetItemIDFromHotkey(EHotkey.RB) != player.tandemButtonBefore {
      if ItemID.IsValid(player.tandemButtonBefore) {
        equipment.QueueRequest(HotkeyAssignmentRequest.Construct(player.tandemButtonBefore, EHotkey.RB, player, EHotkeyRequestType.Assign));
      } else {
        data.ClearItemFromHotkey(EHotkey.RB);
      }
    }
    // (Not "test reset:": the harness leaves those lines out of what it reads.)
    TandemNative.Log(s"test arms: the tests' off our V (\(ItemID.IsValid(worn) ? TandemNames.Of(ItemID.GetTDBID(worn)) : "none")), its own back (\(ItemID.IsValid(before) ? TandemNames.Of(ItemID.GetTDBID(before)) : "none"))");
  }

  // Arm cyberware (combat-coverage.md, "Arm cyberware"): installed as a
  // build installs it (EquipRequest into its equipment area, what the
  // ripperdoc's equip does, final.reds ProcessBuildCyberware), then drawn:
  // a drawn arm is the weapon in AttachmentSlots.WeaponRight.
  private static func Arms(game: GameInstance, player: ref<PlayerPuppet>, what: String) -> Void {
    if !IsDefined(player) {
      TandemNative.Log("test arms: no V");
      return;
    }
    let equipment = GameInstance.GetScriptableSystemsContainer(game).Get(n"EquipmentSystem") as EquipmentSystem;
    if Equals(what, "report") {
      TandemNative.Log(s"test arms: \(TandemBladeTest.ArmsReport(game, player))");
      return;
    }
    if Equals(what, "launcher ready") {
      TandemBladeTest.LauncherReady(game, player);
      return;
    }
    if Equals(what, "launcher draw") {
      // What the button's own script asks when the game takes it (final.reds
      // EmptyHandsEvents, RequestGadget): with the button held it stays out.
      let draw = new EquipmentSystemWeaponManipulationRequest();
      draw.owner = player;
      draw.requestType = EquipmentManipulationAction.RequestGadget;
      equipment.QueueRequest(draw);
      TandemNative.Log("test arms: launcher asked for as its button does");
      return;
    }
    if Equals(what, "holster") {
      TandemBladeTest.PutAway(player, equipment);
      TandemNative.Log("test arms: holstered");
      return;
    }
    let record = TDBID.Create(what);
    let item = TweakDBInterface.GetItemRecord(record);
    if !IsDefined(item) || !IsDefined(equipment) {
      TandemNative.Log(s"test arms: no item record \(what)");
      return;
    }
    TandemBladeTest.NoteArms(player, EquipmentSystem.GetData(player));
    let id = ItemID.FromTDBID(record);
    // (Worn already: drawn alone. No ripperdoc installs an arm at each draw.)
    if ItemID.GetTDBID(TandemArms.Worn(EquipmentSystem.GetData(player))) != record {
      let install = new EquipRequest();
      install.owner = player;
      install.itemID = id;
      install.addToInventory = !GameInstance.GetTransactionSystem(game).HasItem(player, id);
      equipment.QueueRequest(install);
    }
    let kind = IsDefined(item.ItemType()) ? ToString(item.ItemType().Type()) : "?";
    // A launcher is drawn only while its button is held (let go, it fires):
    // put on the gadget button here, held by the pilot (launcher.pilot).
    if Equals(RPGManager.GetItemType(id), gamedataItemType.Cyb_Launcher) {
      equipment.QueueRequest(HotkeyAssignmentRequest.Construct(id, EHotkey.RB, player, EHotkeyRequestType.Assign));
      TandemNative.Log(s"test arms: \(what) (\(kind)) installed, on the gadget button");
      return;
    }
    // Drawn as the game draws installed arms (EquipmentManipulationAction
    // RequestActiveMeleeware), after the install in the same queue.
    let draw = new EquipmentSystemWeaponManipulationRequest();
    draw.owner = player;
    draw.requestType = EquipmentManipulationAction.RequestActiveMeleeware;
    equipment.QueueRequest(draw);
    TandemNative.Log(s"test arms: \(what) (\(kind)) installed and drawn");
  }

  // A launcher just installed has no round yet (its pool fills slowly), and
  // its button does nothing (final.reds ProjectileLauncherHasCharge): filled.
  // Its rounds before, and what else holds the button back, said.
  private static func LauncherReady(game: GameInstance, player: ref<PlayerPuppet>) -> Void {
    let before = player.GetProjectileLauncherCharges();
    GameInstance.GetStatPoolsSystem(game).RequestSettingStatPoolMaxValue(Cast<StatsObjectID>(player.GetEntityID()), gamedataStatPoolType.ProjectileLauncherCharges, null);
    // The arm as it lies in V's inventory: an item given is a unique one, its
    // id not the one it was asked by (loot.md §13.482). That one on the button
    // is nothing the game can draw, and its slot leaves the HUD (pair-arms
    // 13:35, 2026-12-24).
    let data = EquipmentSystem.GetData(player);
    let items = GameInstance.GetTransactionSystem(game);
    let asked = data.GetItemIDFromHotkey(EHotkey.RB);
    let worn = TandemArms.Worn(data);
    let own = items.HasItem(player, worn) ? worn : TandemWeapons.ItemOf(player, t"Items.ProjectileLauncher");
    data.AssignItemToHotkey(own, EHotkey.RB);
    let button = data.GetItemIDFromHotkey(EHotkey.RB);
    let board = GameInstance.GetBlackboardSystem(game).Get(GetAllBlackboardDefs().UIInteractions);
    let hubs = FromVariant<DialogChoiceHubs>(board.GetVariant(GetAllBlackboardDefs().UIInteractions.DialogChoiceHubs));
    let zone = player.GetPlayerStateMachineBlackboard().GetInt(GetAllBlackboardDefs().PlayerStateMachine.Zones);
    TandemNative.Log(s"test arms: launcher filled (\(before) round(s) before), on the button \(ItemID.IsValid(button) ? TandemNames.Of(ItemID.GetTDBID(button)) : "none"), \(ArraySize(hubs.choiceHubs)) choice hub(s), zone \(zone); in the inventory \(items.HasItem(player, button)) (before \(items.HasItem(player, asked)), the arm worn \(items.HasItem(player, worn))), the button restricted \(PlayerGameplayRestrictions.IsHotkeyRestricted(game, EHotkey.RB))");
  }

  // The arms' slot, what our V holds and the melee state.
  public static func ArmsReport(game: GameInstance, player: ref<PlayerPuppet>) -> String {
    let data = EquipmentSystem.GetData(player);
    let installed = IsDefined(data) ? data.GetActiveItem(gamedataEquipmentArea.ArmsCW) : ItemID.None();
    let held = GameInstance.GetTransactionSystem(game).GetItemInSlot(player, t"AttachmentSlots.WeaponRight") as WeaponObject;
    let melee = player.GetPlayerStateMachineBlackboard().GetInt(GetAllBlackboardDefs().PlayerStateMachine.MeleeWeapon);
    return s"installed \(ItemID.IsValid(installed) ? TandemNames.Of(ItemID.GetTDBID(installed)) : "none"), held \(TandemOutcomes.WeaponText(held)), melee \(melee)";
  }

  private static func Give(game: GameInstance, player: ref<PlayerPuppet>, name: String) -> Void {
    let record = TDBID.Create(name);
    if !IsDefined(player) || !IsDefined(TweakDBInterface.GetItemRecord(record)) {
      TandemNative.Log(s"test give: no item record \(name)");
      return;
    }
    let item = ItemID.FromTDBID(record);
    let given = GameInstance.GetTransactionSystem(game).GiveItem(player, item, 1);
    let draw = new DrawItemRequest();
    draw.owner = player;
    draw.itemID = item;
    let equipment = GameInstance.GetScriptableSystemsContainer(game).Get(n"EquipmentSystem") as EquipmentSystem;
    if IsDefined(equipment) {
      equipment.QueueRequest(draw);
    }
    TandemNative.Log(s"test give: \(name) given (\(given)), drawn");
  }

  // Grenades as a build carries them: in the bag, worn as the gadget, on its
  // button. The button's own thing goes back on it at the reset (ArmsBack).
  private static func Gadget(game: GameInstance, player: ref<PlayerPuppet>, name: String) -> Void {
    let record = TDBID.Create(name);
    let data = IsDefined(player) ? EquipmentSystem.GetData(player) : null;
    if !IsDefined(data) || !IsDefined(TweakDBInterface.GetItemRecord(record)) {
      TandemNative.Log(s"test gadget: no item record \(name)");
      return;
    }
    TandemBladeTest.NoteArms(player, data);
    let items = GameInstance.GetTransactionSystem(game);
    items.GiveItem(player, ItemID.FromTDBID(record), 3);
    // (The one in the bag: a given item's id is its own, as a launcher's,
    // LauncherReady.)
    let own = TandemWeapons.ItemOf(player, record);
    let wear = new EquipRequest();
    wear.owner = player;
    wear.itemID = own;
    let equipment = GameInstance.GetScriptableSystemsContainer(game).Get(n"EquipmentSystem") as EquipmentSystem;
    equipment.QueueRequest(wear);
    equipment.QueueRequest(HotkeyAssignmentRequest.Construct(own, EHotkey.RB, player, EHotkeyRequestType.Assign));
    TandemNative.Log(s"test gadget: \(name) on the gadget button, in the bag \(ItemID.IsValid(own)), the button restricted \(PlayerGameplayRestrictions.IsHotkeyRestricted(game, EHotkey.RB))");
  }

  // The game upgrades a grenade it is given ("Grenade upgraded"): the one asked
  // for is gone the next moment, and its button took the next grenade in the
  // bag (a smoke grenade, thrown for a frag's all along: pair-friendly-fire-rest
  // 2026-12-27). So the one there now whose attack is of the same kind.
  private static func GadgetReady(game: GameInstance, player: ref<PlayerPuppet>, name: String) -> Void {
    let data = IsDefined(player) ? EquipmentSystem.GetData(player) : null;
    let wanted = TandemBladeTest.BlastOf(TDBID.Create(name));
    let found = ItemID.None();
    let items: array<wref<gameItemData>>;
    if IsDefined(data) {
      GameInstance.GetTransactionSystem(game).GetItemList(player, items);
    }
    for item in items {
      if IsNameValid(wanted) && Equals(TandemBladeTest.BlastOf(ItemID.GetTDBID(item.GetID())), wanted) {
        found = item.GetID();
      }
    }
    if !ItemID.IsValid(found) {
      TandemNative.Log(s"test gadget: no grenade of \(NameToString(wanted)) in the bag");
      return;
    }
    data.AssignItemToHotkey(found, EHotkey.RB);
    let button = data.GetItemIDFromHotkey(EHotkey.RB);
    TandemNative.Log(s"test gadget: ready: \(TandemNames.Of(ItemID.GetTDBID(button))) on the button, its attack \(NameToString(TandemBladeTest.BlastOf(ItemID.GetTDBID(button)))), \(GameInstance.GetTransactionSystem(game).GetItemQuantity(player, button)) in the bag");
  }

  // What a grenade's attack is (its effect's tag: frag_explosion), None for
  // another item.
  public static func BlastOf(record: TweakDBID) -> CName {
    let grenade = TweakDBInterface.GetGrenadeRecord(record);
    let attack: wref<Attack_GameEffect_Record> = null;
    if IsDefined(grenade) {
      attack = grenade.Attack() as Attack_GameEffect_Record;
    }
    return IsDefined(attack) ? attack.EffectTag() : n"None";
  }

  private static func Stat(game: GameInstance, player: ref<PlayerPuppet>, name: String) -> Void {
    // "weapon NAME": on the weapon in its hand instead (ChargeTime: the Relic's
    // perk gives it to the blades, without which they never charge).
    let weapon = StrBeginsWith(name, "weapon ") ? GameObject.GetActiveWeapon(player) : null;
    if StrBeginsWith(name, "weapon ") {
      name = StrAfterFirst(name, " ");
      if !IsDefined(weapon) {
        TandemNative.Log(s"test stat: \(name): no weapon in our V's hand");
        return;
      }
    }
    let value = EnumValueFromString("gamedataStatType", name);
    if !IsDefined(player) || value < 0l {
      TandemNative.Log(s"test stat: no stat \(name)");
      return;
    }
    let type = IntEnum<gamedataStatType>(Cast<Int32>(value));
    let more = RPGManager.CreateStatModifier(type, gameStatModifierType.Additive, 1.0);
    let stats = GameInstance.GetStatsSystem(game);
    let on = IsDefined(weapon) ? weapon.GetEntityID() : player.GetEntityID();
    let id = Cast<StatsObjectID>(on);
    stats.AddModifier(id, more);
    ArrayPush(player.tandemTestStats, more);
    ArrayPush(player.tandemTestStatsOn, on);
    TandemNative.Log(s"test stat: \(name) is \(stats.GetStatValue(id, type))");
  }

  private static func Effector(game: GameInstance, player: ref<PlayerPuppet>, name: String) -> Void {
    if !IsDefined(player) {
      return;
    }
    let id = TDBID.Create(name);
    let effectors = GameInstance.GetEffectorSystem(game);
    effectors.ApplyEffector(player.GetEntityID(), player, id);
    ArrayPush(player.tandemTestEffectors, id);
    TandemNative.Log(s"test effector: \(name) put on our V");
  }

  private static func StatsReset(player: ref<PlayerPuppet>) -> Void {
    let game = player.GetGame();
    let taken = ArraySize(player.tandemTestStats) + ArraySize(player.tandemTestEffectors);
    if taken == 0 {
      return;
    }
    let i = 0;
    while i < ArraySize(player.tandemTestStats) {
      GameInstance.GetStatsSystem(game).RemoveModifier(Cast<StatsObjectID>(player.tandemTestStatsOn[i]), player.tandemTestStats[i]);
      i += 1;
    }
    for id in player.tandemTestEffectors {
      GameInstance.GetEffectorSystem(game).RemoveEffector(player.GetEntityID(), id);
    }
    ArrayClear(player.tandemTestStats);
    ArrayClear(player.tandemTestStatsOn);
    ArrayClear(player.tandemTestEffectors);
    TandemNative.Log(s"test stat: \(taken) of the tests' stats and effectors off our V");
  }

  private static func Perk(player: ref<PlayerPuppet>, name: String, times: Int32) -> Void {
    if !IsDefined(player) {
      return;
    }
    let value = EnumValueFromString("gamedataNewPerkType", name);
    if value < 0l {
      TandemNative.Log(s"test perk: no perk type \(name)");
      return;
    }
    let type = IntEnum<gamedataNewPerkType>(Cast<Int32>(value));
    let data = PlayerDevelopmentSystem.GetData(player);
    if !IsDefined(data) {
      TandemNative.Log("test perk: no development data");
      return;
    }
    // A forced buy still needs the perk in its attribute's unlocked list
    // (BuyNewPerk finds it there first, FindNewPerk): a save whose Reflexes
    // are too low to have unlocked it bought nothing (instance c,
    // 2026-12-01). Unlocked as the attribute's level would unlock it.
    let unlocked = false;
    if !data.IsNewPerkUnlocked(type) {
      unlocked = data.UnlockNewPerk(type);
    }
    // Up to that level, not past it (a save may hold it bought already).
    let bought = 0;
    let tries = 0;
    while data.IsNewPerkBought(type) < times && tries < 5 {
      if data.BuyNewPerk(type, true) {
        bought += 1;
      }
      tries += 1;
    }
    TandemNative.Log(s"test perk: \(name) at level \(data.IsNewPerkBought(type)) (\(bought) bought, level \(times) asked, unlocked here \(unlocked))");
  }

  // What ProcessBulletBlockAndDeflect reads (final.reds, DamageSystem).
  public static func Report(game: GameInstance, player: ref<PlayerPuppet>) -> String {
    if !IsDefined(player) {
      return "no V";
    }
    let held = GameInstance.GetTransactionSystem(game).GetItemInSlot(player, t"AttachmentSlots.WeaponRight") as WeaponObject;
    let weapon = IsDefined(held) ? TandemNames.Of(ItemID.GetTDBID(held.GetItemID())) : "none";
    let blade = IsDefined(held) && held.IsBlade();
    let data = PlayerDevelopmentSystem.GetData(player);
    let milestone = IsDefined(data) ? data.IsNewPerkBought(gamedataNewPerkType.Reflexes_Right_Milestone_2) : -1;
    let deflect = IsDefined(data) ? data.IsNewPerkBought(gamedataNewPerkType.Reflexes_Right_Perk_2_1) : -1;
    let dilated = IsDefined(data) ? data.IsNewPerkBought(gamedataNewPerkType.Reflexes_Right_Perk_2_3) : -1;
    let stamina = GameInstance.GetStatPoolsSystem(game).GetStatPoolValue(Cast<StatsObjectID>(player.GetEntityID()), gamedataStatPoolType.Stamina, true);
    let melee = player.GetPlayerStateMachineBlackboard().GetInt(GetAllBlackboardDefs().PlayerStateMachine.MeleeWeapon);
    let state = melee == EnumInt(gamePSMMeleeWeapon.Block) ? "block" : melee == EnumInt(gamePSMMeleeWeapon.Deflect) ? "deflect" : melee == EnumInt(gamePSMMeleeWeapon.Parried) ? "parried" : s"\(melee)";
    let time = GameInstance.GetTimeSystem(game).IsTimeDilationActive() ? "dilated" : "normal";
    return s"weapon \(weapon) (blade \(blade)), milestone 2 level \(milestone), deflect \(deflect), dilation deflect \(dilated), stamina \(FloatToStringPrec(stamina, 1))%, melee \(state), time \(time)";
  }
}
