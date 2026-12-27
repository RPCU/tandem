// What our V uses for good, with no trace that can be read back
// (docs/architecture/progression.md, "Save progression"): a carry capacity
// shard (+2 CarryCapacity, which a booster raises for a time too) and the
// black market's three permanent foods (the save's own counter of each stops
// at the fourth). So each is counted where the game adds it, carried in our
// V's record (vrecord::Snapshot::used) and, at home, used once more the
// game's own way.
//
// The count lives as long as what it counts: both are the V in memory's
// until a save holds it, and gone at a load. It starts again with a record's
// baseline; a record that goes on keeps it.
//
// Kinds (vrecord::Used): 0 carry shards, 1 health, 2 stamina, 3 memory food.

// Noted by the hooks below since the tick last took them.
@addField(PlayerPuppet)
public let m_tandemUsedCarry: Int32;

@addField(PlayerPuppet)
public let m_tandemUsedHealth: Int32;

@addField(PlayerPuppet)
public let m_tandemUsedStamina: Int32;

@addField(PlayerPuppet)
public let m_tandemUsedMemory: Int32;

// Something came into our V's pack or left it since the tick last looked
// (OnItemAddedToInventory, Loot.reds; OnItemBeingRemovedFromInventory).
@addField(PlayerPuppet)
public let m_tandemPackMoved: Bool;

// Something our V gained since: an item, more of a stack, eddies. Not ammo,
// which comes and goes in every fight and has no effect on V to wait for.
@addField(PlayerPuppet)
public let m_tandemPackGained: Bool;

// (By the hooks: the V's own fields alone.)
@addMethod(PlayerPuppet)
public func TandemPackCame(data: wref<gameItemData>) -> Void {
  if !IsDefined(data) || !data.HasTag(n"Ammo") {
    this.m_tandemPackMoved = true;
    this.m_tandemPackGained = true;
  }
}

// job thread safe: writes a field of the V it runs on; the tick reads it.
@wrapMethod(PlayerPuppet)
protected cb func OnItemBeingRemovedFromInventory(evt: ref<ItemBeingRemovedEvent>) -> Bool {
  if !IsDefined(evt.itemData) || !evt.itemData.HasTag(n"Ammo") {
    this.m_tandemPackMoved = true;
  }
  return wrappedMethod(evt);
}

// A stack grown or shrunk: the eddies most of all.
// job thread safe: writes fields of the V it runs on; the tick reads them.
@wrapMethod(PlayerPuppet)
protected cb func OnItemChangedEvent(evt: ref<ItemChangedEvent>) -> Bool {
  if evt.difference > 0 {
    this.TandemPackCame(evt.itemData);
  }
  return wrappedMethod(evt);
}

public class TandemUsedForGood {
  // By kind; always four.
  private let m_counts: array<Int32>;
  // When the pack last changed, as the tick saw it (world time; before the
  // first: long ago).
  private let m_movedAt: Float;
  // When our V last gained something (as above), and the levels it had then.
  private let m_gainedAt: Float;
  private let m_levels: Int32;
  private let m_levelsAt: Float;

  public static func New() -> ref<TandemUsedForGood> {
    let used = new TandemUsedForGood();
    used.m_counts = [0, 0, 0, 0];
    used.m_movedAt = -100.0;
    used.m_gainedAt = -100.0;
    used.m_levels = -1;
    return used;
  }

  public func SinceMoved(game: GameInstance) -> Float {
    return EngineTime.ToFloat(GameInstance.GetSimTime(game)) - this.m_movedAt;
  }

  public func SinceGain(game: GameInstance) -> Float {
    return EngineTime.ToFloat(GameInstance.GetSimTime(game)) - this.m_gainedAt;
  }

  // A level more, of V or of one of its skills: a gain. Its XP alone is not
  // (it comes with every shot): the steady write has it. Asked twice a second.
  private func TakeLevels(player: ref<PlayerPuppet>, now: Float) -> Void {
    if now - this.m_levelsAt < 0.5 && now >= this.m_levelsAt {
      return;
    }
    this.m_levelsAt = now;
    let data = PlayerDevelopmentSystem.GetData(player);
    if !IsDefined(data) {
      return;
    }
    let levels = 0;
    let kinds = TandemVRecord.XpKinds();
    for kind in kinds {
      levels += Max(data.GetProficiencyLevel(kind), 0);
    }
    if this.m_levels >= 0 && levels > this.m_levels {
      this.m_gainedAt = now;
    }
    this.m_levels = levels;
  }

  public static func NameOf(kind: Int32) -> String {
    let names = ["carry shard", "health food", "stamina food", "memory food"];
    return kind >= 0 && kind < 4 ? names[kind] : "unknown";
  }

  // A status effect that came onto our V: a carry shard's, by the tag the
  // game adds its +2 for (each time it comes: as the game's own test).
  public static func Note(player: ref<PlayerPuppet>, evt: ref<ApplyStatusEffectEvent>) -> Void {
    if IsDefined(evt.staticData) && evt.staticData.GameplayTagsContains(n"CarryShard") {
      player.m_tandemUsedCarry += 1;
      TandemNative.Log(s"used for good: a carry shard's effect on our V (new \(evt.isNewApplication), at a spawn \(evt.isAppliedOnSpawn))");
    }
  }

  // What the hooks noted on our V, into the count (every tick, and before
  // each read of it). Game thread.
  public func Take(player: ref<PlayerPuppet>) -> Void {
    if !IsDefined(player) {
      return;
    }
    let now = EngineTime.ToFloat(GameInstance.GetSimTime(player.GetGame()));
    if player.m_tandemPackMoved {
      player.m_tandemPackMoved = false;
      this.m_movedAt = now;
    }
    if player.m_tandemPackGained {
      player.m_tandemPackGained = false;
      this.m_gainedAt = now;
    }
    this.TakeLevels(player, now);
    let noted = [player.m_tandemUsedCarry, player.m_tandemUsedHealth, player.m_tandemUsedStamina, player.m_tandemUsedMemory];
    player.m_tandemUsedCarry = 0;
    player.m_tandemUsedHealth = 0;
    player.m_tandemUsedStamina = 0;
    player.m_tandemUsedMemory = 0;
    let kind = 0;
    while kind < 4 {
      if noted[kind] > 0 {
        this.m_counts[kind] += noted[kind];
        TandemNative.Log(s"used for good: \(noted[kind]) \(TandemUsedForGood.NameOf(kind)), \(this.m_counts[kind]) since this V's record or load");
      }
      kind += 1;
    }
  }

  // A record begins: what was used before is in the save it starts from.
  public func Restart(player: ref<PlayerPuppet>) -> Void {
    this.Take(player);
    this.m_counts = [0, 0, 0, 0];
  }

  public func Snap(which: Int32, player: ref<PlayerPuppet>) -> Void {
    this.Take(player);
    let kind = 0;
    while kind < 4 {
      TandemWorldOverlay.SnapUsed(which, kind, this.m_counts[kind]);
      kind += 1;
    }
  }

  // What a round has left to use for V, all kinds.
  public static func Left() -> Int32 {
    return TandemWorldOverlay.FixUsed(0) + TandemWorldOverlay.FixUsed(1) + TandemWorldOverlay.FixUsed(2) + TandemWorldOverlay.FixUsed(3);
  }

  // A round of the trip home: each one the record has more of, used once
  // more. Counted as it is made (never twice, whatever the next round reads);
  // one the game refuses is not counted, and asked again.
  public func Give(game: GameInstance, player: ref<PlayerPuppet>) -> Void {
    let kind = 0;
    while kind < 4 {
      let left = TandemWorldOverlay.FixUsed(kind);
      while left > 0 {
        left -= 1;
        if kind == 0 ? this.GiveCarry(game, player) : this.GiveFood(game, player, kind) {
          this.m_counts[kind] += 1;
          TandemNative.Log(s"home: a \(TandemUsedForGood.NameOf(kind)) of the session used for our V");
        } else {
          TandemNative.Log(s"home: a \(TandemUsedForGood.NameOf(kind)) of the session not taken by the game");
          left = 0;
        }
      }
      kind += 1;
    }
  }

  // As PlayerPuppet.OnStatusEffectApplied does for the tag CarryShard.
  private func GiveCarry(game: GameInstance, player: ref<PlayerPuppet>) -> Bool {
    let more = RPGManager.CreateStatModifier(gamedataStatType.CarryCapacity, gameStatModifierType.Additive, 2.0);
    return GameInstance.GetStatsSystem(game).AddSavedModifier(Cast<StatsObjectID>(player.GetEntityID()), more);
  }

  // As ConsumeAction.ProcessPermanentFood does: the value the save's own
  // counter names added for good, then the counter and what the panel shows
  // of the next one (core's EatFood: never past the list's last).
  private func GiveFood(game: GameInstance, player: ref<PlayerPuppet>, kind: Int32) -> Bool {
    let values: array<Float>;
    let shown: array<Float>;
    let stat = gamedataStatType.Health;
    let counts = gamedataStatType.HealthBonusBlackmarket;
    if kind == 1 {
      values = TDB.GetFloatArray(t"Items.PermanentHealthFood.healthIncreasePerUse");
      shown = values;
    } else if kind == 2 {
      stat = gamedataStatType.StaminaRegenRateAdd;
      counts = gamedataStatType.StaminaRegenBonusBlackmarket;
      values = TDB.GetFloatArray(t"Items.PermanentStaminaRegenFood.staminaRegenRateIncreasePerUse");
      shown = TDB.GetFloatArray(t"Items.PermanentStaminaRegenFood.staminaNotificationValues");
    } else {
      stat = gamedataStatType.MemoryRegenRateMult;
      counts = gamedataStatType.MemoryRegenBonusBlackmarket;
      values = TDB.GetFloatArray(t"Items.PermanentMemoryRegenFood.memoryRegenRateIncreasePerUse");
      shown = TDB.GetFloatArray(t"Items.PermanentMemoryRegenFood.memoryNotificationValues");
    }
    let steps = ArraySize(values);
    if steps == 0 {
      return false;
    }
    let counter = Cast<Int32>(player.GetPermanentFoodBonus(counts));
    let index = TandemWorldOverlay.FoodIndex(counter, steps);
    let next = TandemWorldOverlay.FoodCounter(counter, steps);
    let stats = GameInstance.GetStatsSystem(game);
    let id = Cast<StatsObjectID>(player.GetEntityID());
    if !stats.AddSavedModifier(id, RPGManager.CreateStatModifier(stat, gameStatModifierType.Additive, values[index])) {
      return false;
    }
    if next != counter && next < ArraySize(shown) {
      player.SetPermanentFoodBonus(counts, Cast<Float>(next));
      stats.RemoveAllModifiers(id, counts, true);
      stats.AddSavedModifier(id, RPGManager.CreateStatModifier(counts, gameStatModifierType.Additive, shown[next]));
    }
    return true;
  }
}

// ---- where the game adds them ----

// job thread safe: our V's own counter, on the V the event is for (its
// events come one at a time); the tick takes it.
@wrapMethod(PlayerPuppet)
protected cb func OnStatusEffectApplied(evt: ref<ApplyStatusEffectEvent>) -> Bool {
  let result = wrappedMethod(evt);
  TandemUsedForGood.Note(this, evt);
  return result;
}

// job thread safe: our V's own counter. The tick, which reads it and puts it
// back to 0, never runs beside a hook (research engine/re.md §13.229); two
// foods eaten at one instant would be needed to lose one.
@wrapMethod(ConsumeAction)
private final func ProcessPermanentFood(gameInstance: GameInstance) -> Void {
  wrappedMethod(gameInstance);
  let player = GetPlayer(gameInstance);
  let data = this.GetItemData();
  if !IsDefined(player) || !IsDefined(data) {
    return;
  }
  let id = data.GetID();
  if id == t"Items.PermanentHealthFood" {
    player.m_tandemUsedHealth += 1;
  } else if id == t"Items.PermanentStaminaRegenFood" {
    player.m_tandemUsedStamina += 1;
  } else if id == t"Items.PermanentMemoryRegenFood" {
    player.m_tandemUsedMemory += 1;
  }
}
