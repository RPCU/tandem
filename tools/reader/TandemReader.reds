// (test, never shipped) What a save holds of our V, read by the game's own
// systems with or without tandem installed: tools/scenarios/
// hostworld-no-tandem.sh puts this one file in r6/scripts/tandem-reader of
// an instance, compares what it says on both sides of taking tandem away,
// and removes it. It uses nothing of tandem's, writes nothing to V, and
// speaks through Codeware's ModLog (channel TandemReader).
//
// Three reads, 10 s apart from the V's attach, each between `begin N` and
// `end N LINES`: the last one is compared (the first ones say a V still
// settling after its load).

public class TandemReaderCallback extends DelayCallback {
  public let m_player: wref<PlayerPuppet>;
  public let m_read: Int32;

  public func Call() -> Void {
    let player = this.m_player;
    if !IsDefined(player) {
      return; // that world is gone
    }
    TandemReader.Read(player, this.m_read);
    if this.m_read < 3 {
      TandemReader.Later(player, this.m_read + 1);
    }
  }
}

public abstract class TandemReader {
  public static func Log(text: String) -> Void {
    ModLog(n"TandemReader", s"reader: \(text)");
  }

  public static func Later(player: ref<PlayerPuppet>, read: Int32) -> Void {
    let callback = new TandemReaderCallback();
    callback.m_player = player;
    callback.m_read = read;
    GameInstance.GetDelaySystem(player.GetGame()).DelayCallback(callback, 10.0, false);
  }

  public static func Read(player: ref<PlayerPuppet>, read: Int32) -> Void {
    let game = player.GetGame();
    let stats = GameInstance.GetStatsSystem(game);
    let id = Cast<StatsObjectID>(player.GetEntityID());
    let lines = 3;
    TandemReader.Log(s"begin \(read)");
    TandemReader.Log(s"carry \(FloatToStringPrec(stats.GetStatValue(id, gamedataStatType.CarryCapacity), 2)) cyberware \(FloatToStringPrec(stats.GetStatValue(id, gamedataStatType.Humanity), 2))");
    let health = player.GetPermanentFoodBonus(gamedataStatType.HealthBonusBlackmarket);
    let stamina = player.GetPermanentFoodBonus(gamedataStatType.StaminaRegenBonusBlackmarket);
    let memory = player.GetPermanentFoodBonus(gamedataStatType.MemoryRegenBonusBlackmarket);
    TandemReader.Log(s"foods \(Cast<Int32>(health)) \(Cast<Int32>(stamina)) \(Cast<Int32>(memory))");
    TandemReader.Log(s"raised health \(FloatToStringPrec(stats.GetStatValue(id, gamedataStatType.Health), 2)) stamina \(FloatToStringPrec(stats.GetStatValue(id, gamedataStatType.StaminaRegenRateAdd), 4)) memory \(FloatToStringPrec(stats.GetStatValue(id, gamedataStatType.MemoryRegenRateMult), 4))");
    let items: array<wref<gameItemData>>;
    GameInstance.GetTransactionSystem(game).GetItemList(player, items);
    for item in items {
      if IsDefined(item) {
        TandemReader.Item(item);
        lines += 1;
      }
    }
    TandemReader.Log(s"end \(read) \(lines)");
  }

  // One line an item: its record and seed, how many, what the game saved on
  // a unique one (tier, upgrades, level, rolls), and its parts by slot.
  private static func Item(item: wref<gameItemData>) -> Void {
    let id = item.GetID();
    let record = ItemID.GetTDBID(id);
    let text = s"item \(TDBID.ToNumber(record)) \(ItemID.GetRngSeed(id)) x\(item.GetQuantity())";
    if Equals(ItemID.GetStructure(id), gamedataItemStructure.Unique) {
      let kept = [gamedataStatType.Quality, gamedataStatType.IsItemPlus, gamedataStatType.WasItemUpgraded, gamedataStatType.ItemLevel, gamedataStatType.Level, gamedataStatType.PowerLevel, gamedataStatType.LootLevel, gamedataStatType.RandomCurveInput, gamedataStatType.IsItemCrafted];
      text += " stats";
      for stat in kept {
        text += s" \(FloatToStringPrec(item.GetStatValueByType(stat), 3))";
      }
      let slots: array<TweakDBID>;
      item.GetUsedSlotsOnItem(slots);
      for slot in slots {
        if item.HasPartInSlot(slot) {
          let part: InnerItemData; // assigned on every path
          item.GetItemPart(part, slot);
          let partId = InnerItemData.GetItemID(part);
          let partRecord = ItemID.GetTDBID(partId);
          text += s" part \(TDBID.ToNumber(slot))=\(TDBID.ToNumber(partRecord)):\(ItemID.GetRngSeed(partId))";
        }
      }
    }
    TandemReader.Log(text);
  }
}

@wrapMethod(PlayerPuppet)
protected cb func OnGameAttached() -> Bool {
  let result = wrappedMethod();
  if !this.IsReplacer() {
    TandemReader.Later(this, 1);
  }
  return result;
}
