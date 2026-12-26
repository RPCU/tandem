// What a V shows, as item records, and putting it on a puppet. Items go
// through the TransactionSystem from script: NCO's native path (hand-numbered
// vtable slots) crashed on 2.5 (docs/research/engine-knowledge.md §5).

public abstract class TandemOutfit {
  // The slots a V's visible clothes sit in. Since 2.0 a wardrobe outfit
  // overrides the others and is only seen in its own slot. The underwear's
  // two are a puppet's too (Modest; a shower's look): hidden with the rest.
  // Glasses, masks and visors, all of the face's area, go in Eyes, never in
  // Face (every clothing record of 2.51; EquipmentSystem's own CreateSlotInfo
  // too): left out until 2026-12-24, a partner's glasses were not counted
  // with what it wears, nor hidden and faded with it (partner-woman).
  public static func Slots() -> array<TweakDBID> {
    return [
      t"AttachmentSlots.Head", t"AttachmentSlots.Eyes", t"AttachmentSlots.Face", t"AttachmentSlots.Chest",
      t"AttachmentSlots.Torso", t"AttachmentSlots.Legs", t"AttachmentSlots.Feet",
      t"AttachmentSlots.Outfit", t"AttachmentSlots.UnderwearTop", t"AttachmentSlots.UnderwearBottom"
    ];
  }

  // The clothes `owner` shows, as the inventory paper doll finds them: for
  // every paper-doll area the wardrobe's item (not the stat item), unless the
  // area is hidden. What is sent to the other players.
  public static func Shown(owner: ref<GameObject>) -> array<TweakDBID> {
    let shown: array<TweakDBID>;
    let player = owner as PlayerPuppet;
    let equipment = IsDefined(player) ? EquipmentSystem.GetData(player) : null;
    if !IsDefined(equipment) {
      return shown;
    }
    for area in equipment.GetPaperDollEquipAreas() {
      let item = equipment.GetVisualItemInSlot(area.areaType);
      if ItemID.IsValid(item) && EquipmentSystem.IsClothing(item) && !equipment.IsSlotHidden(area.areaType) {
        ArrayPush(shown, ItemID.GetTDBID(item));
      }
    }
    return shown;
  }

  // Our game's own nudity setting: 1 shown, 2 hidden.
  public static func Nudity(game: GameInstance) -> Int32 {
    return GameInstance.GetCharacterCustomizationSystem(game).IsNudityAllowed() ? 1 : 2;
  }

  // What a puppet wears in our game: the clothes its player's game shows,
  // and, when our own game is censored (no nudity), the basic underwear
  // wherever they leave the body bare, as our game does for our own V
  // (EquipmentSystemPlayerData.GetPaperDollSlots, IsBuildCensored). Never
  // more than theirs shows; less only where ours would never show it (a
  // shower in theirs, uncensored, without underwear).
  public static func Modest(game: GameInstance, records: array<TweakDBID>) -> array<TweakDBID> {
    if TandemOutfit.Nudity(game) == 1 {
      return records;
    }
    let top = false;
    let bottom = false;
    for record in records {
      let area = EquipmentSystem.GetEquipAreaType(ItemID.FromTDBID(record));
      if Equals(area, gamedataEquipmentArea.Outfit) {
        top = true;
        bottom = true;
      } else if Equals(area, gamedataEquipmentArea.InnerChest) || Equals(area, gamedataEquipmentArea.OuterChest) || Equals(area, gamedataEquipmentArea.UnderwearTop) {
        top = true;
      } else if Equals(area, gamedataEquipmentArea.Legs) || Equals(area, gamedataEquipmentArea.UnderwearBottom) {
        bottom = true;
      }
    }
    let out = records;
    if !top {
      ArrayPush(out, t"Items.Underwear_Basic_01_Top");
    }
    if !bottom {
      ArrayPush(out, t"Items.Underwear_Basic_01_Bottom");
    }
    return out;
  }

  // Puts the records on `puppet` the way the game dresses a puppet of V
  // (EquipmentSystemPlayerData.ChangeAppearanceToItem): a preview copy, then
  // that copy in the item's placement slot. Answers how many were placed.
  // Garments only spawn when the puppet's record names its own gender
  // (puppet.tweak, engine-knowledge.md §13.4).
  public static func WearPreview(puppet: ref<GameObject>, records: array<TweakDBID>) -> Int32 {
    let transactions = GameInstance.GetTransactionSystem(puppet.GetGame());
    let placed = 0;
    for record in records {
      // One preview copy of a garment for the body's life: given again at
      // every change of its player's clothes (each change wears them all
      // again), its inventory grew by a copy of each, every time. Looked for
      // by its record: its id is the garment's own with a flag set, and
      // FromTDBID makes another garment each time (loot.md §13.482).
      let preview = TandemWeapons.ItemOf(puppet, record, true);
      if !ItemID.IsValid(preview) {
        let item = ItemID.FromTDBID(record);
        transactions.GivePreviewItemByItemID(puppet, item);
        preview = transactions.CreatePreviewItemID(item);
      }
      if transactions.AddItemToSlot(puppet, EquipmentSystem.GetPlacementSlot(preview), preview, true) {
        placed += 1;
      }
    }
    return placed;
  }

  // The shape of its player's V on `puppet`: its face's regions, breast size
  // and long nails (morph targets, by Codeware's call on the body's own
  // manager, which keeps them for the parts and garments that come later).
  // Only what it does not wear yet; a region of theirs back to the default
  // is asked for as None. `clothes`: what it is about to wear.
  public static func Shape(puppet: ref<Entity>, player: Uint32, clothes: array<TweakDBID>) -> Void {
    let parts = TandemNative.TakeShape(puppet, player, TandemOutfit.ChestCovered(clothes));
    if ArraySize(parts) == 0 {
      return;
    }
    let said = "";
    let put = true;
    let i = 0;
    while i + 1 < ArraySize(parts) {
      put = puppet.ApplyMorphTarget(parts[i + 1], parts[i], 1.0) && put;
      said += s" \(NameToString(parts[i])) \(NameToString(parts[i + 1]))";
      i += 2;
    }
    if put {
      TandemNative.Log(s"player \(player): their shape:\(said)");
    } else {
      TandemDegraded.Fallback("face shape", s"player \(player): its body has no morph target manager: the default face (\(said))");
    }
  }

  // Is a garment over the chest, as the game's own controller of a V's
  // breasts asks it (research appearance.md §13.519)?
  public static func ChestCovered(clothes: array<TweakDBID>) -> Bool {
    for record in clothes {
      let slot = TandemOutfit.SlotOf(record);
      if slot == t"AttachmentSlots.Torso" || slot == t"AttachmentSlots.Chest" || slot == t"AttachmentSlots.Outfit" {
        return true;
      }
    }
    return false;
  }

  // Are shoes among them, as the game's own feet controller asks it: a thing
  // in the feet's slot, or a whole outfit that hides the feet?
  public static func Shod(body: ref<GameObject>, clothes: array<TweakDBID>) -> Bool {
    for record in clothes {
      let slot = TandemOutfit.SlotOf(record);
      if slot == t"AttachmentSlots.Feet" {
        return true;
      }
      if slot == t"AttachmentSlots.Outfit" && GameInstance.GetTransactionSystem(body.GetGame()).MatchVisualTagByItemID(ItemID.FromTDBID(record), body, n"hide_S1") {
        return true;
      }
    }
    return false;
  }

  // A woman's look has both pairs of her feet: the one her shoes ask for, on
  // each change of them, asked again while the last change is not done.
  public static func Feet(puppet: ref<TandemPuppet>, body: wref<Entity>) -> Void {
    if puppet.feet == puppet.feetPut || !IsDefined(body) {
      return;
    }
    let keys = TandemNative.WearFeet(body, puppet.player, puppet.feet == 2);
    if keys == -2 {
      return;
    }
    puppet.feetPut = puppet.feet;
    if keys > 0 {
      TandemNative.Log(s"player \(puppet.player): their feet \(puppet.feet == 2 ? "in shoes" : "bare") (\(keys) keys)");
    }
  }

  // Empties the slots these records went in.
  public static func TakeOff(puppet: ref<GameObject>, records: array<TweakDBID>) -> Void {
    let transactions = GameInstance.GetTransactionSystem(puppet.GetGame());
    for record in records {
      transactions.RemoveItemFromSlot(puppet, EquipmentSystem.GetPlacementSlot(ItemID.FromTDBID(record)));
    }
  }

  // From the clothes `worn` to `items`: what stays is left on. Taken off and
  // put on again in one go it would be the same copy, still leaving its slot.
  // But one that shares its slot with a garment that goes (a clothing mod's)
  // is put on again: the slot shows one, and it was emptied.
  public static func Change(puppet: ref<GameObject>, worn: array<TweakDBID>, items: array<TweakDBID>) -> Void {
    let off: array<TweakDBID>;
    let on: array<TweakDBID>;
    for record in worn {
      if !ArrayContains(items, record) {
        ArrayPush(off, record);
      }
    }
    for record in items {
      let again = !ArrayContains(worn, record);
      let slot = TandemOutfit.SlotOf(record);
      for gone in off {
        again = again || TDBID.IsValid(slot) && TandemOutfit.SlotOf(gone) == slot;
      }
      if again {
        ArrayPush(on, record);
      }
    }
    TandemOutfit.TakeOff(puppet, off);
    TandemOutfit.WearPreview(puppet, on);
  }

  public static func Same(a: array<TweakDBID>, b: array<TweakDBID>) -> Bool {
    if ArraySize(a) != ArraySize(b) {
      return false;
    }
    let i = 0;
    while i < ArraySize(a) {
      if a[i] != b[i] {
        return false;
      }
      i += 1;
    }
    return true;
  }

  // The slot an item record goes in (its first placement slot).
  public static func SlotOf(record: TweakDBID) -> TweakDBID {
    let data = TweakDBInterface.GetItemRecord(record);
    if !IsDefined(data) {
      return TDBID.None();
    }
    let slots: array<wref<AttachmentSlot_Record>>;
    data.PlacementSlots(slots);
    if ArraySize(slots) == 0 {
      return TDBID.None();
    }
    return slots[0].GetID();
  }
}

// (measure) What happens to items in a puppet's slots, in the log.
public class TandemSlotWatch extends AttachmentSlotsScriptCallback {
  public let label: String;

  public func OnItemEquipped(slot: TweakDBID, item: ItemID) -> Void {
    TandemNative.Log(s"slots \(this.label): equipped \(TandemNames.Of(ItemID.GetTDBID(item))) in \(TandemNames.Of(slot))");
  }

  public func OnItemEquippedVisual(slot: TweakDBID, item: ItemID) -> Void {
    TandemNative.Log(s"slots \(this.label): visual of \(TandemNames.Of(ItemID.GetTDBID(item))) in \(TandemNames.Of(slot))");
  }

  public func OnItemUnequipped(slot: TweakDBID, item: ItemID) -> Void {
    TandemNative.Log(s"slots \(this.label): unequipped \(TandemNames.Of(ItemID.GetTDBID(item))) from \(TandemNames.Of(slot))");
  }

  public func OnItemUnequippedComplete(slot: TweakDBID, item: ItemID) -> Void {
    TandemNative.Log(s"slots \(this.label): unequip complete \(TandemNames.Of(ItemID.GetTDBID(item))) from \(TandemNames.Of(slot))");
  }
}
