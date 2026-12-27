// (test, never shipped) What a save holds of our V, read by the game's own
// systems with or without tandem installed. tools/no-tandem-check.sh puts
// this file in r6/scripts/tandem_reader of a test instance and its one native in
// red4ext/plugins/tandem (plugin/reader), compares what it says on both
// sides of taking tandem away, and removes both. It uses nothing of
// tandem's and writes nothing to V.
//
// Three reads, 10 s apart from the V's attach, each between `begin N` and
// `end N LINES`: the last one is compared (the first ones say a V still
// settling after its load).

public native class TandemReaderLog extends IScriptable {
  public static native func Write(text: String)
}

public class TandemReaderCallback extends DelayCallback {
  public let m_player: wref<PlayerPuppet>;
  public let m_read: Int32;

  public func Call() -> Void {
    let player = this.m_player;
    if !IsDefined(player) {
      return; // that world is gone
    }
    if this.m_read == 0 {
      TandemReader.Log("playing"); // the world's clock runs: past the loading screen
    } else {
      TandemReader.Read(player, this.m_read);
    }
    if this.m_read < 3 {
      TandemReader.Later(player, this.m_read + 1);
    }
  }
}

public abstract class TandemReader {
  public static func Log(text: String) -> Void {
    TandemReaderLog.Write(s"reader: \(text)");
  }

  public static func Later(player: ref<PlayerPuppet>, read: Int32) -> Void {
    let callback = new TandemReaderCallback();
    callback.m_player = player;
    callback.m_read = read;
    GameInstance.GetDelaySystem(player.GetGame()).DelayCallback(callback, read == 0 ? 2.0 : 10.0, false);
  }

  public static func Read(player: ref<PlayerPuppet>, read: Int32) -> Void {
    let game = player.GetGame();
    let stats = GameInstance.GetStatsSystem(game);
    let id = Cast<StatsObjectID>(player.GetEntityID());
    let lines = 4;
    TandemReader.Log(s"begin \(read)");
    TandemReader.Log(s"carry \(FloatToStringPrec(stats.GetStatValue(id, gamedataStatType.CarryCapacity), 2)) cyberware \(FloatToStringPrec(stats.GetStatValue(id, gamedataStatType.Humanity), 2))");
    let health = player.GetPermanentFoodBonus(gamedataStatType.HealthBonusBlackmarket);
    let stamina = player.GetPermanentFoodBonus(gamedataStatType.StaminaRegenBonusBlackmarket);
    let memory = player.GetPermanentFoodBonus(gamedataStatType.MemoryRegenBonusBlackmarket);
    TandemReader.Log(s"foods \(Cast<Int32>(health)) \(Cast<Int32>(stamina)) \(Cast<Int32>(memory))");
    TandemReader.Log(s"raised health \(FloatToStringPrec(stats.GetStatValue(id, gamedataStatType.Health), 2)) stamina \(FloatToStringPrec(stats.GetStatValue(id, gamedataStatType.StaminaRegenRateAdd), 4)) memory \(FloatToStringPrec(stats.GetStatValue(id, gamedataStatType.MemoryRegenRateMult), 4))");
    TandemReader.Ride(game, player);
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

  // The vehicle V sits in, V's seat, and who sits behind the driver (a
  // partner's body there as the save was made: pair-pillion-save).
  private static func Ride(game: GameInstance, player: ref<PlayerPuppet>) -> Void {
    let ride: wref<VehicleObject>;
    if !VehicleComponent.GetVehicle(game, player, ride) || !IsDefined(ride) {
      TandemReader.Log("ride none");
      return;
    }
    let slot = n"None";
    VehicleComponent.GetMountedSlotName(game, player, slot);
    let behind = VehicleComponent.IsSlotOccupied(game, ride.GetEntityID(), n"seat_back_left");
    TandemReader.Log(s"ride \(TDBID.ToNumber(ride.GetRecordID())) in \(NameToString(slot)) behind \(behind ? "somebody" : "nobody")");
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

// Where the game is, for tools/instance.sh's keys (load).
@wrapMethod(SingleplayerMenuGameController)
protected cb func OnInitialize() -> Bool {
  let result = wrappedMethod();
  TandemReader.Log("menu open");
  return result;
}

@wrapMethod(SingleplayerMenuGameController)
protected cb func OnUninitialize() -> Bool {
  TandemReader.Log("menu closed");
  return wrappedMethod();
}

// (The main menu's background scene attaches a V too.)
@wrapMethod(PlayerPuppet)
protected cb func OnGameAttached() -> Bool {
  let result = wrappedMethod();
  if !this.IsReplacer() && !GameInstance.GetSystemRequestsHandler().IsPreGame() {
    TandemReader.Later(this, 0);
  }
  return result;
}
