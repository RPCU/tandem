// A V's arms on the others' screens (docs/architecture/players.md, "Arm
// cyberware"): holstered, the arms of the arm cyberware it wears, sent in its
// look (the arms group, core's puppets::ArmsGroup); drawn, the cyberware's
// weapon item in the puppet's hand brings arms and hands of its own, and the
// puppet's own arms are hidden while it is there, as photo mode does with V's.

public abstract class TandemArms {
  // The arms group our V's look is sent with: the one of the arm cyberware
  // it wears (the appearance of the cyberware's holstered item, as the
  // inventory's and photo mode's V show it), or the plain arms.
  public static func Ours(player: ref<PlayerPuppet>) -> String {
    let data = EquipmentSystem.GetData(player);
    if !IsDefined(data) {
      return TandemPuppetRules.ArmsGroup("");
    }
    return TandemArms.GroupOf(ItemID.GetTDBID(TandemArms.Worn(data)));
  }

  // The arm cyberware worn: what is in its equipment area. Never the game's
  // GetActiveMeleeWare, which answers weapons only: the launcher's category
  // is Cyberware, and its arm was never sent (pair-arms, 2026-12-24).
  public static func Worn(data: ref<EquipmentSystemPlayerData>) -> ItemID {
    let i = 0;
    while i < data.GetNumberOfSlots(gamedataEquipmentArea.ArmsCW, true) {
      let item = data.GetItemInEquipSlot(gamedataEquipmentArea.ArmsCW, i);
      if ItemID.IsValid(item) {
        return item;
      }
      i += 1;
    }
    return ItemID.None();
  }

  // The arms group of an arm cyberware record (TDBID.None: none worn).
  public static func GroupOf(cyberware: TweakDBID) -> String {
    let record = TweakDBInterface.GetWeaponItemRecord(cyberware);
    if !IsDefined(record) {
      return TandemPuppetRules.ArmsGroup("");
    }
    let holstered = record.HolsteredItem();
    if !IsDefined(holstered) {
      return TandemPuppetRules.ArmsGroup("");
    }
    return TandemPuppetRules.ArmsGroup(NameToString(holstered.AppearanceName()));
  }

  // Is this held record an arm cyberware (the game's own test in photo mode:
  // its equip area, PhotoModePlayerEntityComponent.PutOnFakeItem)?
  public static func IsArms(record: TweakDBID) -> Bool {
    if !TDBID.IsValid(record) {
      return false;
    }
    let item = TweakDBInterface.GetItemRecord(record);
    return IsDefined(item) && IsDefined(item.EquipArea()) && Equals(item.EquipArea().Type(), gamedataEquipmentArea.ArmsCW);
  }

  // The arm cyberware in one of the body's hands (spawned there), or none.
  public static func Drawn(body: ref<GameObject>) -> TweakDBID {
    let transactions = GameInstance.GetTransactionSystem(body.GetGame());
    let right = transactions.GetItemInSlot(body, t"AttachmentSlots.WeaponRight");
    if IsDefined(right) && TandemArms.IsArms(ItemID.GetTDBID(right.GetItemID())) {
      return ItemID.GetTDBID(right.GetItemID());
    }
    let left = transactions.GetItemInSlot(body, t"AttachmentSlots.WeaponLeft");
    if IsDefined(left) && TandemArms.IsArms(ItemID.GetTDBID(left.GetItemID())) {
      return ItemID.GetTDBID(left.GetItemID());
    }
    return TDBID.None();
  }

  // A puppet's own arms against what its hands hold (PuppetDriving, each
  // tick once dressed).
  public static func Drive(system: ref<TandemSystem>, puppet: ref<TandemPuppet>, body: ref<GameObject>) -> Void {
    if !IsDefined(body) {
      return;
    }
    let drawn = TandemArms.Drawn(body);
    let step = TandemPuppetRules.ArmsStep(TDBID.IsValid(drawn), puppet.armsHidden, puppet.armsCheckAt, system.Now());
    if step == 0 {
      return;
    }
    let hide = step == 1;
    let parts = hide ? TandemArms.Hide(body, puppet) : TandemArms.ShowAgain(body, puppet);
    let said = Equals(parts, "") ? "no part changed" : parts;
    if hide && !puppet.armsHidden {
      TandemNative.Log(s"arms: player \(puppet.player)'s own arms hidden, \(TandemNames.Of(drawn)) drawn in its hand: \(said)");
    } else if !hide {
      TandemNative.Log(s"arms: player \(puppet.player)'s own arms shown again: \(said)");
    } else if NotEquals(parts, "") {
      TandemNative.LogDebug(s"arms: player \(puppet.player)'s own arms hidden again: \(parts)");
    }
    puppet.armsHidden = hide;
    puppet.armsCheckAt = system.Now() + 1.0;
  }

  // The body's own arm parts (its look's components, TandemPuppetRules.
  // ArmsPart) that are on, switched off and kept in `armsOff`; answers
  // them, "N parts (names)", or "" when none.
  public static func Hide(body: ref<GameObject>, puppet: ref<TandemPuppet>) -> String {
    let names = "";
    let count = 0;
    let components = body.GetComponents();
    for component in components {
      let name = component.GetName();
      if component.IsEnabled() && TandemPuppetRules.ArmsPart(NameToString(name)) {
        component.Toggle(false);
        if !ArrayContains(puppet.armsOff, name) {
          ArrayPush(puppet.armsOff, name);
        }
        names += (count == 0 ? "" : ", ") + NameToString(name);
        count += 1;
      }
    }
    return count == 0 ? "" : s"\(count) parts (\(names))";
  }

  // Only the parts Hide switched off, on again (one the look or its clothes
  // had off before stays off); answers them as Hide does.
  public static func ShowAgain(body: ref<GameObject>, puppet: ref<TandemPuppet>) -> String {
    let names = "";
    let count = 0;
    let components = body.GetComponents();
    for component in components {
      let name = component.GetName();
      if !component.IsEnabled() && ArrayContains(puppet.armsOff, name) {
        component.Toggle(true);
        names += (count == 0 ? "" : ", ") + NameToString(name);
        count += 1;
      }
    }
    ArrayClear(puppet.armsOff);
    return count == 0 ? "" : s"\(count) parts (\(names))";
  }
}
