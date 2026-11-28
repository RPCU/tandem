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
//
// Solo or in a session; nothing here is saved (a test game never saves).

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
    return false;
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
    // Up to that level, not past it (a save may hold it bought already).
    let bought = 0;
    let tries = 0;
    while data.IsNewPerkBought(type) < times && tries < 5 {
      if data.BuyNewPerk(type, true) {
        bought += 1;
      }
      tries += 1;
    }
    TandemNative.Log(s"test perk: \(name) at level \(data.IsNewPerkBought(type)) (\(bought) bought, level \(times) asked)");
  }

  // What ProcessBulletBlockAndDeflect reads (final.reds, DamageSystem).
  public static func Report(game: GameInstance, player: ref<PlayerPuppet>) -> String {
    if !IsDefined(player) {
      return "no V";
    }
    let held = GameInstance.GetTransactionSystem(game).GetItemInSlot(player, t"AttachmentSlots.WeaponRight") as WeaponObject;
    let weapon = IsDefined(held) ? TDBID.ToStringDEBUG(ItemID.GetTDBID(held.GetItemID())) : "none";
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
