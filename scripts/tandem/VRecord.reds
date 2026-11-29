// The trip home's ends (docs/architecture/progression.md, "The trip
// home"): our V's baseline once the host's world may apply, its record
// beside tandem.ini every 5 s in the session, and, once our own save has
// loaded, the record's gains given back the game's own way, then one quick
// save. Rules in core (progress::Home, tandem/vrecord.hpp), asked through
// TandemWorldOverlay (HostWorldNatives.reds); the leave itself is
// Saves.reds' (Leave's Home mode: our save loaded, never a save of the
// host's world).

public class TandemVRecord {
  private let m_game: GameInstance;
  private let m_story: wref<TandemStorySystem>;
  private let m_lastWrite: Float;
  // The join's save: 0 none this session, 1 written, -1 failed.
  private let m_joinSaved: Int32;
  // The V as loaded was read for this load.
  private let m_loadedRead: Bool;
  // Giving: when the requests were queued, and done.
  private let m_givenAt: Float;
  private let m_given: Bool;
  // Our save after the giving: 0 no word yet, 1 written, -1 failed.
  private let m_saved: Int32;
  private let m_asked: Bool;
  private let m_listening: Bool;

  public func Start(game: GameInstance, story: ref<TandemStorySystem>) -> Void {
    this.m_game = game;
    this.m_story = story;
    this.m_joinSaved = 0;
    this.m_loadedRead = false;
    this.m_given = false;
    this.m_givenAt = 0.0;
    this.m_asked = false;
    // A world was loaded: the host's world went with the old one; a record
    // not applied waits for its V (once this world plays).
    TandemWorldOverlay.HomeLoaded(this.Now());
    if TandemWorldOverlay.RecordLoad() {
      TandemNative.Log("home: a co-op record of our V waits on disk: given once this world plays, if it is that V");
    }
    if !this.m_listening {
      GameInstance.GetSystemRequestsHandler().RegisterToCallback(n"OnSavingComplete", this, n"OnSaved");
      this.m_listening = true;
    }
  }

  public func Stop() -> Void {
    if this.m_listening {
      GameInstance.GetSystemRequestsHandler().UnregisterFromCallback(n"OnSavingComplete", this, n"OnSaved");
      this.m_listening = false;
    }
  }

  private func Now() -> Float {
    return EngineTime.ToFloat(GameInstance.GetEngineTime(this.m_game));
  }

  public func JoinSaved(success: Bool) -> Void {
    this.m_joinSaved = success ? 1 : -1;
  }

  // script logic: engine glue (save locks, the record's writes) and the
  // dispatch of progress::Home's actions, which decide (tests/vrecord_test.cpp).
  public func Tick(now: Float, isHost: Bool, inSession: Bool, playing: Bool) -> Void {
    let guest = inSession && !isHost;
    let story = this.m_story;
    let heldEarly = IsDefined(story) && story.HeldEarly();
    // A test game never saves (saves = off): its disk is its own world.
    let loadedForJoin = heldEarly || this.m_joinSaved > 0 || !TandemWorldOverlay.SavesOn();
    // Settling after a load: our V as loaded, read once it plays.
    if !this.m_loadedRead && playing && TandemWorldOverlay.HomeStep() == 3 && TandemWorldOverlay.RecordPending() {
      this.m_loadedRead = true;
      this.Snapshot(2);
    }
    // A test game never saves (Save counts it written): its own lock, there
    // until it ends, blocks nothing (the trip home waited 120 s for it,
    // 2026-11-29).
    let blocked = false;
    if TandemWorldOverlay.HomeStep() == 5 && TandemWorldOverlay.SavesOn() {
      let locks: array<gameSaveLock>;
      blocked = GameInstance.IsSavingLocked(this.m_game, locks);
    }
    let action = TandemWorldOverlay.HomeTick(now, guest && TandemWorldOverlay.Enabled(), loadedForJoin, playing, blocked, this.m_asked ? this.m_saved : 0, this.m_given && now - this.m_givenAt >= 1.0);
    switch action {
      case 1:
        // No save of our own world before this session (joined in place
        // without the join's save): the host's world is not applied.
        TandemNative.Log("home: no save of our own world before this session: the host's world is not applied");
        TandemDegraded.State("host world", "no save of our own world was made before the join");
        break;
      case 2:
        this.Snapshot(0);
        TandemWorldOverlay.RecordBegin(Cast<Uint64>(Cast<Int64>(now * 1000.0)));
        TandemWorldOverlay.RecordWrite();
        this.m_lastWrite = now;
        TandemNative.Log("home: in the host's world; our V's record begins (written beside tandem.ini)");
        TandemCoop.Notice(this.m_game, "HostWorld-In");
        break;
      case 3:
        TandemNative.Log("home: the join's save failed: our own world this session");
        TandemDegraded.State("host world", "the save of our own world before the join failed");
        break;
      case 4:
        this.Give(now);
        break;
      case 5:
        this.Save();
        break;
      case 6:
        TandemNative.Log("home: our V's co-op gains are given and saved");
        TandemCoop.Notice(this.m_game, "HostWorld-Home");
        break;
      case 7:
        TandemNative.Log("home: the co-op record on disk is not this V's (another save, or played on): it waits");
        TandemDegraded.Fallback("v record held", "the loaded V is not the one the record was taken from");
        TandemCoop.Notice(this.m_game, "HostWorld-Held");
        break;
      case 8:
        TandemNative.Log("home: our V's gains are given, but the save was not written: save to keep them");
        TandemDegraded.Fallback("v record failed", "the save after the gains was not written");
        TandemCoop.Notice(this.m_game, "HostWorld-SaveNow");
        break;
      default:
        break;
    }
    // In the host's world: the record, every 5 s.
    if guest && TandemWorldOverlay.Overlay() && now - this.m_lastWrite >= 5.0 {
      this.m_lastWrite = now;
      this.Snapshot(1);
      TandemWorldOverlay.RecordWrite();
    }
  }

  // Our V's tier 1 into snapshot `which` (0 baseline, 1 now, 2 as loaded).
  private func Snapshot(which: Int32) -> Void {
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    TandemWorldOverlay.SnapClear(which);
    let dev = PlayerDevelopmentSystem.GetInstance(player);
    let profs = [gamedataProficiencyType.Level, gamedataProficiencyType.StreetCred, gamedataProficiencyType.CoolSkill, gamedataProficiencyType.IntelligenceSkill, gamedataProficiencyType.ReflexesSkill, gamedataProficiencyType.StrengthSkill, gamedataProficiencyType.TechnicalAbilitySkill, gamedataProficiencyType.Espionage];
    for prof in profs {
      TandemWorldOverlay.SnapXp(which, IntToString(EnumInt(prof)), dev.GetTotalProfExperience(player, prof));
    }
    let i = 0;
    let perks = EnumInt(gamedataNewPerkType.Count);
    while i < perks {
      let level = dev.IsNewPerkBought(player, IntEnum<gamedataNewPerkType>(i));
      if level > 0 {
        TandemWorldOverlay.SnapPerk(which, IntToString(i), level);
      }
      i += 1;
    }
    let data = PlayerDevelopmentSystem.GetData(player);
    if IsDefined(data) {
      let attributes = data.GetAttributes();
      for attribute in attributes {
        TandemWorldOverlay.SnapAttribute(which, IntToString(EnumInt(attribute.attributeName)), attribute.value);
      }
    }
    let transactions = GameInstance.GetTransactionSystem(this.m_game);
    TandemWorldOverlay.SnapMoney(which, transactions.GetItemQuantity(player, MarketSystem.Money()));
    let items: array<wref<gameItemData>>;
    transactions.GetItemList(player, items);
    let money = MarketSystem.Money();
    let moneyRecord = ItemID.GetTDBID(money);
    for item in items {
      if IsDefined(item) {
        let id = item.GetID();
        let record = ItemID.GetTDBID(id);
        if record != moneyRecord {
          TandemWorldOverlay.SnapItem(which, record, ItemID.GetRngSeed(id), item.GetQuantity());
        }
      }
    }
    if which == 1 {
      // The ledger as it stands, given back with the rest.
      TandemWorldOverlay.RecordLedgerClear();
      let words = TandemStory.CarryWords();
      for word in words {
        TandemWorldOverlay.RecordLedger(s"\(Cast<Int64>(word / 4294967296ul)) \(Cast<Int64>(word % 4294967296ul))");
      }
    }
  }

  // The record's gains, the game's own way: XP (its level-ups give their
  // points), attributes and perks bought, money and items by their ids, the
  // ledger. Requests are queued; the save waits a second (Tick).
  // script logic: the game's own giving calls, one per gain vrecord::Diff
  // worked out in core; the loops only repeat a request per point or level.
  private func Give(now: Float) -> Void {
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      TandemDegraded.Fallback("v record failed", "no V to give the gains to");
      this.m_given = true;
      this.m_givenAt = now;
      return;
    }
    TandemWorldOverlay.GainsTake();
    let container = GameInstance.GetScriptableSystemsContainer(this.m_game);
    let dev = container.Get(n"PlayerDevelopmentSystem") as PlayerDevelopmentSystem;
    let i = 0;
    let count = TandemWorldOverlay.GainXpCount();
    while i < count {
      let request = new AddExperience();
      request.Set(player, TandemWorldOverlay.GainXpAmount(i), IntEnum<gamedataProficiencyType>((StringToInt(TandemWorldOverlay.GainXpName(i)))), false);
      dev.QueueRequest(request);
      i += 1;
    }
    let data = PlayerDevelopmentSystem.GetData(player);
    i = 0;
    count = TandemWorldOverlay.GainAttributeCount();
    while i < count {
      let stat = IntEnum<gamedataStatType>((StringToInt(TandemWorldOverlay.GainAttributeName(i))));
      let have = IsDefined(data) ? Cast<Int32>(data.GetAttributeValue(stat)) : 0;
      let points = TandemWorldOverlay.GainAttributePoints(i);
      while have < points {
        let request = new BuyAttribute();
        request.Set(player, stat);
        dev.QueueRequest(request);
        have += 1;
      }
      i += 1;
    }
    i = 0;
    count = TandemWorldOverlay.GainPerkCount();
    while i < count {
      let perk = IntEnum<gamedataNewPerkType>((StringToInt(TandemWorldOverlay.GainPerkName(i))));
      let have = PlayerDevelopmentSystem.GetInstance(player).IsNewPerkBought(player, perk);
      let level = TandemWorldOverlay.GainPerkLevel(i);
      while have < level {
        let request = new BuyNewPerk();
        request.Set(player, perk);
        dev.QueueRequest(request);
        have += 1;
      }
      i += 1;
    }
    let transactions = GameInstance.GetTransactionSystem(this.m_game);
    let money = TandemWorldOverlay.GainMoney();
    if money > 0 {
      transactions.GiveItem(player, MarketSystem.Money(), money);
    } else if money < 0 {
      transactions.RemoveItem(player, MarketSystem.Money(), -money);
    }
    let items: array<wref<gameItemData>>;
    transactions.GetItemList(player, items);
    i = 0;
    count = TandemWorldOverlay.GainItemCount();
    let missing = 0;
    while i < count {
      let record = TandemWorldOverlay.GainItemRecord(i);
      let seed = TandemWorldOverlay.GainItemSeed(i);
      let quantity = TandemWorldOverlay.GainItemQuantity(i);
      if quantity > 0 {
        let id = seed == 0u ? ItemID.FromTDBID(record) : ItemID.CreateFromSeedWithOffset(record, seed, 0);
        if !transactions.GiveItem(player, id, quantity) {
          missing += 1;
        }
      } else if quantity < 0 {
        let taken = false;
        for item in items {
          if IsDefined(item) {
            let id = item.GetID();
            if ItemID.GetTDBID(id) == record && ItemID.GetRngSeed(id) == seed {
              taken = transactions.RemoveItem(player, id, -quantity);
              break;
            }
          }
        }
        if !taken {
          missing += 1;
        }
      }
      i += 1;
    }
    if missing > 0 {
      TandemDegraded.Fallback("v record failed", s"\(missing) item change(s) of the session could not be made");
    }
    // The ledger: what we did in co-op, as the session left it.
    let words: array<Uint64>;
    i = 0;
    count = TandemWorldOverlay.RecordLedgerCount();
    while i < count {
      let parts = StrSplit(TandemWorldOverlay.RecordLedgerLine(i), " ");
      if ArraySize(parts) == 2 {
        let high = Cast<Uint64>(Cast<Int64>(StringToInt(parts[0]))) % 4294967296ul;
        let low = Cast<Uint64>(Cast<Int64>(StringToInt(parts[1]))) % 4294967296ul;
        ArrayPush(words, high * 4294967296ul + low);
      }
      i += 1;
    }
    let story = this.m_story;
    if count > 0 && IsDefined(story) {
      story.LedgerFromRecord(words);
    }
    TandemWorldOverlay.RecordApplied();
    TandemNative.Log(s"home: our V's gains given: \(TandemWorldOverlay.GainXpCount()) XP kinds, \(TandemWorldOverlay.GainPerkCount()) perks, \(TandemWorldOverlay.GainAttributeCount()) attributes, money \(money), \(TandemWorldOverlay.GainItemCount()) item changes (\(missing) not made), \(count) ledger words");
    this.m_given = true;
    this.m_givenAt = now;
  }

  private func Save() -> Void {
    this.m_saved = 0;
    this.m_asked = true;
    if !TandemWorldOverlay.SavesOn() {
      TandemNative.Log("home: a test game (saves = off): no save, counted as written");
      this.m_saved = 1;
      return;
    }
    TandemNative.Log("home: saving our V with its co-op gains (quick save)");
    GameInstance.GetSystemRequestsHandler().QuickSave();
  }

  // game thread only: a system requests handler callback, as Saves.reds'
  // OnSavingComplete; it only records the game's word for the tick.
  protected cb func OnSaved(success: Bool, locks: array<gameSaveLock>) -> Bool {
    TandemNative.HookRan(n"VRecord.TandemVRecord.OnSaved");
    if this.m_asked {
      this.m_saved = success ? 1 : -1;
    }
    return false;
  }
}
