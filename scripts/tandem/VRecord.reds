// The trip home's ends (docs/architecture/progression.md, "The trip
// home", "Save progression"): our V's baseline once the host's world may
// apply, its record beside tandem.ini every 5 s in the session, and, once
// our own save has loaded, the record given back the game's own way
// (vrecord::Restore, round by round), then one quick save; the record is
// applied at a save's word, never before. Rules in core (progress::Home, tandem/vrecord.hpp), asked through
// TandemWorldOverlay (HostWorldNatives.reds); the leave itself is
// Saves.reds' (Leave's Home mode: our save loaded, never a save of the
// host's world).

public class TandemVRecord {
  private let m_game: GameInstance;
  private let m_story: wref<TandemStorySystem>;
  // World time, the story tick's `now`, as all of this class's times;
  // `m_tickAt`, the last tick's.
  private let m_lastWrite: Float;
  private let m_tickAt: Float;
  // The join's save: 0 none this session, 1 written, -1 failed.
  private let m_joinSaved: Int32;
  // The V as loaded: when it was last read for this load (-1.0: not yet).
  private let m_loadedAt: Float;
  // Giving: when the requests were queued, and done.
  private let m_givenAt: Float;
  private let m_given: Bool;
  // Our save after the giving: 0 no word yet, 1 written, -1 failed.
  private let m_saved: Int32;
  private let m_asked: Bool;
  private let m_listening: Bool;
  // The items' restore after the giving: its round (0 none), the next one's
  // time.
  private let m_fixRound: Int32;
  private let m_fixAt: Float;
  // Item stats this restore set aside (Kept): "record seed stat" each,
  // and how many of the steps left they are.
  private let m_kept: array<String>;
  // FixTake's part steps (their places) that ask for what the item's own build
  // has there already (FindBuilt).
  private let m_built: array<Int32>;
  // The V now's unique items, their own state read a few a tick.
  private let m_dataItems: array<wref<gameItemData>>;
  private let m_dataNext: Int32;
  // A save of the game was written since the giving ended (any: ours, the
  // player's, an autosave): it holds the gains.
  private let m_savedAny: Bool;
  // The giving's rounds ran (a V was there), and their save lock is on.
  private let m_gave: Bool;
  private let m_giveLock: Bool;
  // The security lockers our V handed its weapons to while its record is
  // in force (Lockers): what they hold is our V's, counted in the V now;
  // `m_lockerBack`, each one's take-back asked. Their items as last read
  // (a locker out of our world keeps its last read).
  private let m_lockers: array<EntityID>;
  private let m_lockerBack: array<Bool>;
  private let m_heldIn: array<EntityID>;
  private let m_held: array<wref<gameItemData>>;
  private let m_heldRecord: array<TweakDBID>;
  private let m_heldSeed: array<Uint32>;
  private let m_heldCount: array<Int32>;
  // What our V took back in the host's world from a security locker it had
  // filled before the session (our own save's locker, which still holds it
  // at home): counted out of the V now, by record and seed (Lockers);
  // `m_outLeft`, what a snapshot has still to count out.
  private let m_outRecord: array<TweakDBID>;
  private let m_outSeed: array<Uint32>;
  private let m_outCount: array<Int32>;
  private let m_outLeft: array<Int32>;
  // ...and the locker each came from (its entity id's hash).
  private let m_outLocker: array<Uint64>;
  // At home: when our save's lockers were last looked at (TakeFromLockers).
  private let m_lockersAt: Float;
  // This load's verdict on our bags of the world before it is said.
  private let m_bagsSaid: Bool;
  // This world was loaded inside our session as a guest (the pause menu's
  // load): that save is our own world on disk; and the V as it loaded is
  // read as the baseline at the first settled read (`m_loadBaseline`).
  private let m_loadedInSession: Bool;
  // The unique items our V holds, each under the seed the record knows it by
  // (NameItems), and those seeds with their records.
  private let m_namedIds: array<ItemID>;
  private let m_namedSeeds: array<Uint32>;
  private let m_namedKeys: array<Uint64>;
  private let m_loadBaseline: Bool;
  // The unique items that came since the pack was last read.
  private let m_cameSince: array<ItemID>;
  // Steps of the last giving that could not be made (told then: SayLeft).
  private let m_left: Int32;
  // Our V before the giving, for the evening's sum (Evening.reds), and the
  // unique items it was to give.
  private let m_before: ref<TandemEvening>;
  private let m_newItems: Int32;
  // What our V used for good, counted since this load or its record's
  // beginning (UsedForGood.reds).
  private let m_used: ref<TandemUsedForGood>;
  // What our V put in our own world's storage in the host's (Stored.reds).
  private let m_stored: ref<TandemStored>;

  public func Start(game: GameInstance, story: ref<TandemStorySystem>) -> Void {
    this.m_game = game;
    this.m_story = story;
    this.m_joinSaved = 0;
    this.m_loadedAt = -1.0;
    this.m_given = false;
    this.m_givenAt = 0.0;
    this.m_asked = false;
    this.m_fixRound = 0;
    ArrayClear(this.m_kept);
    this.m_savedAny = false;
    this.m_gave = false;
    // (a load brings the save's own lock list back: ours is gone with it)
    this.m_giveLock = false;
    ArrayClear(this.m_dataItems);
    this.m_dataNext = 0;
    ArrayClear(this.m_namedIds);
    ArrayClear(this.m_namedSeeds);
    ArrayClear(this.m_namedKeys);
    this.m_bagsSaid = false;
    this.m_loadedInSession = TandemNative.You() != 0u && !TandemNative.IsHost();
    this.m_loadBaseline = false;
    this.m_used = TandemUsedForGood.New();
    this.ForgetLockers();
    // A session begun again in a world that is still the host's (a
    // checkpoint's join): its record stays in hand, its way home stays by our
    // own save. (A world loaded clears that first: LeaveReset, or this
    // system's first start in it.)
    if IsDefined(story) && !story.FirstInWorld() && TandemWorldOverlay.TripHome() {
      TandemNative.Log("home: this world is still a host's: our V's record goes on, home by our own save");
    } else {
      // A world was loaded (Story.reds Begin told it): the host's world went
      // with the old one; a record not applied waits for its V (once this
      // world plays). Or a session begins in a world loaded before: the gains
      // given in no save yet stay in hand, and the join's save's stamp.
      if IsDefined(story) && !story.JustLoaded() {
        TandemWorldOverlay.HomeLoaded(this.Now(), false);
      }
      if TandemWorldOverlay.RecordLoad() {
        TandemNative.Log("home: a co-op record of our V waits on disk: given once this world plays, if it is that V");
      }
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

  private func Stored() -> ref<TandemStored> {
    if !IsDefined(this.m_stored) {
      this.m_stored = TandemStored.New(this.m_game);
    }
    return this.m_stored;
  }

  // A move on the storage screen while the storage is locked (Trade.reds):
  // how many of the item may go, noted as asked; 0: none. In the host's
  // world alone: before it applies and while the gains are given at home,
  // the record does not read our V.
  public func StoreMove(item: wref<gameItemData>, amount: Int32, taking: Bool) -> Int32 {
    if !TandemWorldOverlay.Overlay() || !IsDefined(item) {
      return 0;
    }
    // (The host's quest props go back to it as we leave: never stored.)
    let props: array<TweakDBID>;
    if IsDefined(this.m_story) {
      props = this.m_story.SessionItemRecords();
    }
    if !taking && ArrayContains(props, ItemID.GetTDBID(item.GetID())) {
      return 0;
    }
    let may = this.Stored().May(item, amount, taking);
    if may <= 0 {
      return 0;
    }
    if !taking && Equals(ItemID.GetStructure(item.GetID()), gamedataItemStructure.Unique) {
      // Its own state as it goes, under its name (picked up a moment ago, it
      // has none yet): read a few items a tick otherwise.
      if TandemVRecord.HasState(item.GetID()) && !ArrayContains(this.m_namedIds, item.GetID()) {
        this.NameItem(item.GetID());
      }
      this.ReadData(1, item);
    }
    this.Stored().Asked(item.GetID(), may, taking);
    return may;
  }

  // The move was made: the item's data where it is now.
  public func StoreMoved(id: ItemID, storage: wref<GameObject>) -> Void {
    this.Stored().Settle();
    if IsDefined(storage) {
      this.Stored().Data(id, GameInstance.GetTransactionSystem(this.m_game).GetItemData(storage, id));
    }
  }

  // In the V now, as what a security locker holds (Lockers).
  private func SnapStored() -> Void {
    let stored = this.Stored();
    stored.Settle();
    let i = 0;
    while i < stored.Size() {
      let id = stored.IdAt(i);
      let record = ItemID.GetTDBID(id);
      let count = stored.CountAt(i) - this.TakeOut(record, ItemID.GetRngSeed(id), stored.CountAt(i));
      if count > 0 {
        TandemWorldOverlay.SnapItem(1, record, this.SeedOf(id), count);
        if Equals(ItemID.GetStructure(id), gamedataItemStructure.Unique) && IsDefined(stored.DataAt(i)) {
          ArrayPush(this.m_dataItems, stored.DataAt(i));
        }
      }
      i += 1;
    }
  }

  private func Used() -> ref<TandemUsedForGood> {
    if !IsDefined(this.m_used) {
      this.m_used = TandemUsedForGood.New();
    }
    return this.m_used;
  }

  // World time, the story tick's clock (Story.reds Now).
  private func Now() -> Float {
    return EngineTime.ToFloat(GameInstance.GetSimTime(this.m_game));
  }

  // Said once our V is beside the host (GuestNotes.reds).
  private func WorldNote(key: String) -> Void {
    let notes: ref<TandemGuestNotes> = null;
    if IsDefined(this.m_story) {
      notes = this.m_story.GuestNotes();
    }
    if IsDefined(notes) {
      notes.World(key);
    }
  }

  public func JoinSaved(success: Bool) -> Void {
    this.m_joinSaved = success ? 1 : -1;
    // Gains given before it, in no save until this one (a session that had no
    // host's world, left since): the join's save holds them.
    if success && TandemWorldOverlay.RecordOwing() {
      TandemWorldOverlay.RecordApplied();
      TandemNative.Log("home: the join's save holds our V's co-op gains: the record is applied");
    }
  }

  // script logic: engine glue (save locks, the record's writes) and the
  // dispatch of progress::Home's actions, which decide (tests/vrecord_test.cpp).
  public func Tick(now: Float, isHost: Bool, inSession: Bool, playing: Bool) -> Void {
    this.m_tickAt = now;
    this.Used().Take(GetPlayer(this.m_game));
    let guest = inSession && !isHost;
    let story = this.m_story;
    let heldEarly = IsDefined(story) && story.HeldEarly();
    // Given, in no save yet: the first save written since holds the gains
    // and their stamp, and the record is applied by its word (never before:
    // a game closed between the giving and a save gives them again at the
    // next load).
    if this.m_savedAny {
      this.m_savedAny = false;
      if TandemWorldOverlay.RecordOwing() {
        TandemWorldOverlay.RecordApplied();
        TandemNative.Log("home: a save holds our V's co-op gains: the record is applied");
      }
    }
    // A test game never saves (saves = off): its disk is its own world. A
    // world loaded for the join is on disk only when the game has a
    // checkpoint of its playthrough (the death menu's own test before the
    // same load): a new V made for the join has none, and keeps its own
    // world (progress::OwnSaveOnDisk).
    let handler = GameInstance.GetSystemRequestsHandler();
    // (True with any other playthrough's save on disk: a new V's way home
    // loaded the level 30 V of another one, and the new V was gone, 2026-12-31.)
    let checkpoint = IsDefined(handler) && handler.HasLastCheckpoint() && !(IsDefined(story) && story.NewVUnsaved());
    let loadedForJoin = TandemWorldOverlay.TripHome() || TandemSaveRules.OwnSaveOnDisk(TandemWorldOverlay.SavesOn(), this.m_joinSaved, heldEarly, this.m_loadedInSession, checkpoint);
    // Settling after a load: our V as loaded, read once it plays and again
    // each second until core gives or holds the record (a V read on its
    // first frames differs from the one that plays on: progress::Home,
    // kHomeHeldAfter).
    if playing && TandemWorldOverlay.HomeStep() == 3 && TandemWorldOverlay.RecordPending() && (this.m_loadedAt < 0.0 || now - this.m_loadedAt >= 1.0) {
      this.m_loadedAt = now;
      this.Snapshot(2);
      // A load inside the session: the V as it loaded, before anything it
      // earns while the record is judged (up to kHomeHeldAfter), is the
      // baseline of a record begun for it (another save's: the session's
      // record held). Read after that, those gains were in no record.
      if this.m_loadedInSession && !this.m_loadBaseline {
        this.m_loadBaseline = true;
        this.Used().Restart(GetPlayer(this.m_game));
        this.Snapshot(0);
      }
    }
    // A test game never saves (Save counts it written): its own lock, there
    // until it ends, blocks nothing (the trip home waited 120 s for it,
    // 2026-11-29).
    let blocked = false;
    if TandemWorldOverlay.HomeStep() == 5 && TandemWorldOverlay.SavesOn() {
      let locks: array<gameSaveLock>;
      blocked = GameInstance.IsSavingLocked(this.m_game, locks);
    }
    // The save word core waits on: the join's while it waits for the join's
    // save (step 1), else our home save's. (An earlier trip's home save,
    // written, made a failed join's save count as written: the host's
    // world applied with no save of our own world behind it.)
    let saved = TandemWorldOverlay.HomeStep() == 1 ? this.m_joinSaved : (this.m_asked ? this.m_saved : 0);
    let action = TandemWorldOverlay.HomeTick(now, guest && TandemWorldOverlay.Enabled(), loadedForJoin, playing, blocked, saved, this.m_given && now - this.m_givenAt >= 1.0);
    switch action {
      case 1:
        // No save of our own world before this session (joined in place
        // without the join's save): the host's world is not applied.
        TandemNative.Log("home: no save of our own world before this session: the host's world is not applied");
        TandemDegraded.State("host world", "no save of our own world was made before the join");
        break;
      case 2:
        // A record in hand, in no save yet (given at this load, or the
        // last session's with nothing loaded since: a checkpoint's join
        // again), goes on as this session's: its baseline stays the save's V.
        // The lockers followed go on with it: a checkpoint's join again
        // loads nothing, and what they hold is still counted in its V now
        // (forgotten here, the second leg's record took the weapons from
        // our V at home). One given at this load forgot them at the load.
        let continues = TandemWorldOverlay.RecordContinues();
        if !continues {
          // (A load inside the session read its baseline as it loaded.)
          if !this.m_loadBaseline {
            this.Used().Restart(GetPlayer(this.m_game));
            this.Snapshot(0);
          }
          this.ForgetLockers();
        }
        // The host's world applies: an earlier session's `host world` (its
        // join's save refused under a lock, or failed) is over, not told
        // again at every session of this game run.
        TandemDegraded.Over("host world");
        TandemWorldOverlay.RecordBegin();
        TandemWorldOverlay.RecordWrite();
        this.m_lastWrite = now;
        if continues {
          TandemNative.Log("home: in the host's world; our V's record goes on from the last session's (in no save yet, saved at home)");
          this.WorldNote("HostWorld-Carried");
        } else {
          TandemNative.Log("home: in the host's world; our V's record begins (written beside tandem.ini)");
          this.WorldNote("HostWorld-In");
        }
        // An earlier session's record waits for its own save: kept, never
        // this session's file (vrecord::FileFor).
        let waiting = TandemWorldOverlay.RecordsWaiting();
        if waiting > 0 {
          TandemNative.Log(s"home: \(waiting) earlier co-op record(s) still wait for the save each came from");
          TandemCoop.Notice(this.m_game, "HostWorld-Waiting");
        }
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
        if this.m_gave {
          TandemNative.Log("home: our V's co-op gains are given and saved");
          if this.m_left == 0 {
            TandemVRecord.SayHome(this.m_game);
          }
          this.SayEvening();
        }
        break;
      case 7:
        let differs = TandemWorldOverlay.RecordMismatch();
        TandemNative.Log(s"home: the co-op record on disk is not this V's (another save, or played on): it waits (\(differs))");
        TandemDegraded.Fallback("v record held", s"the loaded V is not the one the record was taken from: \(differs)");
        // Said once a game run for each record (the status panel keeps it).
        if TandemWorldOverlay.HeldNews() {
          TandemCoop.Notice(this.m_game, "HostWorld-Held");
        }
        break;
      case 8:
        TandemNative.Log("home: our V's gains are given, but the save was not written: save to keep them (the record waits until a save holds them)");
        TandemDegraded.Fallback("v record failed", "the save after the gains was not written");
        TandemCoop.Notice(this.m_game, "HostWorld-SaveNow");
        break;
      default:
        break;
    }
    // A load inside the session: once the trip home has said whose our V is
    // (settled, given or held), whose copy of the items in the bags our V
    // dropped before the load is real (progression.md, "Own bags after a
    // load"; Endpoint::OurBagsAnew).
    let step = TandemWorldOverlay.HomeStep();
    if !this.m_bagsSaid && guest && playing && step != 3 && step != 4 {
      this.m_bagsSaid = true;
      if TandemWorldOverlay.OwnBagsAnew() {
        TandemNative.Log("home: our bags dropped before this load are real (our V is given the record they left)");
      } else {
        TandemNative.Log("home: our bags dropped before this load (if any) go to nobody: our pack is a save's, from before them");
      }
    }
    this.Stored().Settle();
    for used in TandemStreaming.TakeStreamed(TandemStreamKind.SecurityLocker()) {
      this.LockerUsed(used.entity, used.attached);
    }
    // Our save's lockers: what our V took back from them in co-op and no
    // longer has goes, each locker once it is in our world (every 2 s).
    if !guest && now - this.m_lockersAt >= 2.0 && IsDefined(story) && story.LockersKept() > 0 {
      this.m_lockersAt = now;
      story.TakeFromLockers();
    }
    // Home: the record's items set back, a round a second.
    if this.m_fixRound > 0 && now >= this.m_fixAt {
      this.FixRound(now);
    }
    // In the host's world: the record, every 5 s and soon after a gain
    // (progress::WritesNow); its unique items' own state, 24 a tick, a new
    // one's with the write that first has it (m_cameSince).
    if guest && TandemWorldOverlay.Overlay() {
      if TandemProgress.RecordWritesNow(now - this.m_lastWrite, this.Used().SinceMoved(this.m_game), this.Used().SinceGain(this.m_game)) && !this.m_testStill {
        this.m_lastWrite = now;
        this.Snapshot(1);
        TandemWorldOverlay.RecordWrite();
      }
      let read = 0;
      let count = ArraySize(this.m_dataItems);
      while this.m_dataNext < count && read < 24 {
        let item = this.m_dataItems[this.m_dataNext];
        if IsDefined(item) {
          this.ReadData(1, item);
        }
        this.m_dataNext += 1;
        read += 1;
      }
    }
  }

  // A guest's save in the host's world (Saves.reds GuestSave; progression.md,
  // "A guest's save in a session"): our V's record, whole and now (every
  // unique item's own state read at once, not a few a tick), written beside
  // tandem.ini. It is our V's save: the join's save stays our world's, and
  // the record is given to it at its next load. False: not written (not in
  // the host's world, or the file could not be written).
  public func SaveNow() -> Bool {
    if !TandemWorldOverlay.Overlay() {
      return false;
    }
    return this.WriteWhole();
  }

  // (Saves.reds, the way home) Read now, our V could lack what it just used.
  public func PackSettling() -> Bool {
    this.Used().Take(GetPlayer(this.m_game));
    return TandemProgress.PackSettling(this.Used().SinceMoved(this.m_game));
  }

  // The way out of a session whose record is in force (Saves.reds: Leave's
  // Home mode, as our own save is about to load or the game to exit, the
  // session already over): our V as it leaves, written whole. The 5 s write
  // left out what came in its last seconds (a quest's reward as the host
  // quit, a pick-up just before the menu's Leave): lost at home (pass 6).
  // False: no record in force, or not written.
  public func WriteOnLeave() -> Bool {
    if !TandemWorldOverlay.TripHome() || !IsDefined(GetPlayer(this.m_game)) {
      return false;
    }
    return this.WriteWhole();
  }

  // (test: trade-crash) No write but an agreement's: a kill now finds the
  // record as it stood when our V agreed to its trade.
  public let m_testStill: Bool;

  // Our V now into the record, whole, and the record on its way to the disk
  // without waiting for it (Trade.reds: an agreement is said once it is
  // there). False: no record in force, or it could not be posted.
  public func PostNow() -> Bool {
    if !TandemWorldOverlay.Overlay() {
      return false;
    }
    this.ReadWhole();
    return TandemWorldOverlay.RecordWrite();
  }

  // Our V now into the record, every unique item's own state read at once,
  // and the record written.
  private func WriteWhole() -> Bool {
    if this.m_testStill {
      return false;
    }
    this.ReadWhole();
    return TandemWorldOverlay.RecordWriteNow();
  }

  private func ReadWhole() -> Void {
    this.Snapshot(1);
    let count = ArraySize(this.m_dataItems);
    let i = 0;
    while i < count {
      let item = this.m_dataItems[i];
      if IsDefined(item) {
        this.ReadData(1, item);
      }
      i += 1;
    }
    this.m_dataNext = count;
    // On the tick's clock, world time: real time here (EngineTime) put the
    // 5 s writes off after each guest's save for as long as the game had
    // run past the world's clock (a young V: the menus, its character
    // creation, every loading screen and pause since).
    this.m_lastWrite = this.m_tickAt;
  }

  // The stats the game keeps on a unique item as saved modifiers (what its
  // own scripts write: RPGManager's tiers, the crafting system's upgrades
  // and levels, the loot's rolls), in the order they are set back: each
  // input before what the item's curves derive from it (the loot level and
  // roll before the quality, the upgrades before the tier and level).
  public static func ItemStats() -> array<gamedataStatType> {
    return [gamedataStatType.NPCWeaponDropRandomizer, gamedataStatType.LootLevel, gamedataStatType.RandomCurveInput, gamedataStatType.ScalingBlocked, gamedataStatType.IsItemCrafted, gamedataStatType.ItemPurchasedAtVendor, gamedataStatType.IconicCWFromTreasureChestLooted, gamedataStatType.MaxQualityWhenLooted, gamedataStatType.RollForPlusOnMaxQuality, gamedataStatType.RollForPlusBelowMaxQuality, gamedataStatType.ForceQualityHelper, gamedataStatType.WasItemUpgraded, gamedataStatType.Quality, gamedataStatType.IsItemPlus, gamedataStatType.Level, gamedataStatType.PowerLevel, gamedataStatType.ItemLevel];
  }

  // The equipment areas a player fills (weapons, clothes, cyberware,
  // consumables, gadgets); the game's own (fists, the default handgun, the
  // tattoo, the underwear, quest and wheel slots) are left to it.
  // script logic: a table of the game's own enum (each case one area), no
  // rule; core sees only the slots it lets through.
  public static func KeptArea(area: gamedataEquipmentArea) -> Bool {
    switch area {
      case gamedataEquipmentArea.ArmsCW:
      case gamedataEquipmentArea.CardiovascularSystemCW:
      case gamedataEquipmentArea.Consumable:
      case gamedataEquipmentArea.EyesCW:
      case gamedataEquipmentArea.Face:
      case gamedataEquipmentArea.FaceCW:
      case gamedataEquipmentArea.Feet:
      case gamedataEquipmentArea.FrontalCortexCW:
      case gamedataEquipmentArea.Gadget:
      case gamedataEquipmentArea.HandsCW:
      case gamedataEquipmentArea.Head:
      case gamedataEquipmentArea.ImmuneSystemCW:
      case gamedataEquipmentArea.InnerChest:
      case gamedataEquipmentArea.IntegumentarySystemCW:
      case gamedataEquipmentArea.Legs:
      case gamedataEquipmentArea.LegsCW:
      case gamedataEquipmentArea.MusculoskeletalSystemCW:
      case gamedataEquipmentArea.NervousSystemCW:
      case gamedataEquipmentArea.OuterChest:
      case gamedataEquipmentArea.Outfit:
      case gamedataEquipmentArea.QuickSlot:
      case gamedataEquipmentArea.SystemReplacementCW:
      case gamedataEquipmentArea.Weapon:
        return true;
      default:
        return false;
    }
  }

  // A unique item's own state into snapshot `which`: its stats, its parts.
  private func ReadData(which: Int32, item: wref<gameItemData>) -> Void {
    let id = item.GetID();
    let record = ItemID.GetTDBID(id);
    let seed = this.SeedOf(id);
    TandemWorldOverlay.SnapItemData(which, record, seed);
    let stats = TandemVRecord.ItemStats();
    for stat in stats {
      TandemWorldOverlay.SnapItemStat(which, record, seed, EnumInt(stat), item.GetStatValueByType(stat));
    }
    let slots: array<TweakDBID>;
    item.GetUsedSlotsOnItem(slots);
    for slot in slots {
      if item.HasPartInSlot(slot) {
        let part: InnerItemData; // assigned on every path
        item.GetItemPart(part, slot);
        let partId = InnerItemData.GetItemID(part);
        if ItemID.IsValid(partId) {
          TandemWorldOverlay.SnapItemPart(which, record, seed, slot, ItemID.GetTDBID(partId), ItemID.GetRngSeed(partId));
        }
      }
    }
  }

  // The item our V holds by its record and seed (null: none).
  private func Find(items: array<wref<gameItemData>>, record: TweakDBID, seed: Uint32) -> wref<gameItemData> {
    for item in items {
      if IsDefined(item) {
        let id = item.GetID();
        if ItemID.GetTDBID(id) == record && this.SeedOf(id) == seed {
          return item;
        }
      }
    }
    return null;
  }

  // ---- two items of one record and seed ----
  // What our V had before the session comes home as its own save has it,
  // whatever came beside it; what it gained stands beside it as an item of
  // its own. The record knows an item by its record and seed, and co-op gives
  // every player the same seed of a shared item: our V may hold the
  // partner's copy beside its own (dropped by the one, picked up by the
  // other). So each unique item is named once, by its own id, for as long as
  // our V holds it: its seed, or the next one free if another has that name;
  // the second goes home as an item of that next seed. (Until 0.5.0 the
  // last read stood for both: a plain copy stripped our V's own gun at home.)
  private func NameItems(items: array<wref<gameItemData>>) -> Void {
    let ids: array<ItemID>;
    let seeds: array<Uint32>;
    let news: array<ItemID>;
    ArrayClear(this.m_namedKeys);
    for item in items {
      if IsDefined(item) {
        let id = item.GetID();
        let at = ArrayFindFirst(this.m_namedIds, id);
        if at >= 0 {
          ArrayPush(ids, id);
          ArrayPush(seeds, this.m_namedSeeds[at]);
          ArrayPush(this.m_namedKeys, TandemVRecord.NameKey(ItemID.GetTDBID(id), this.m_namedSeeds[at]));
        } else if TandemVRecord.HasState(id) {
          ArrayPush(news, id);
        }
      }
    }
    // What our V stored keeps its name (Stored.reds): a copy of it that came
    // into the pack since (the partner's, one seed) must not take it, with
    // the stored one's state.
    let stored = this.Stored();
    stored.Settle();
    let s = 0;
    while s < stored.Size() {
      let id = stored.IdAt(s);
      let at = ArrayFindFirst(this.m_namedIds, id);
      if at >= 0 && !ArrayContains(ids, id) {
        ArrayPush(ids, id);
        ArrayPush(seeds, this.m_namedSeeds[at]);
        ArrayPush(this.m_namedKeys, TandemVRecord.NameKey(ItemID.GetTDBID(id), this.m_namedSeeds[at]));
      } else if at < 0 && TandemVRecord.HasState(id) {
        ArrayPush(news, id);
      }
      s += 1;
    }
    this.m_namedIds = ids;
    this.m_namedSeeds = seeds;
    this.m_cameSince = news;
    for id in news {
      this.NameItem(id);
    }
  }

  // An item with a state of its own to keep: unique, and no mod. Two equal
  // mods are one to the record, which counts those in the pack and those in
  // an item together (vrecord::Restore).
  // (By the type too: a scope's, a muzzle's or a magazine's record has no
  // category, loot.md §13.482. An item whose record is gone, a removed mod's,
  // has a state: RPGManager.GetItemType would fail on it.)
  private static func HasState(id: ItemID) -> Bool {
    if NotEquals(ItemID.GetStructure(id), gamedataItemStructure.Unique) {
      return false;
    }
    let record = TweakDBInterface.GetItemRecord(ItemID.GetTDBID(id));
    if !IsDefined(record) {
      return true;
    }
    let category = record.ItemCategory();
    if IsDefined(category) && (Equals(category.Type(), gamedataItemCategory.Part) || Equals(category.Type(), gamedataItemCategory.WeaponMod)) {
      return false;
    }
    let type = record.ItemType();
    return !IsDefined(type) || !StrBeginsWith(EnumValueToString("gamedataItemType", Cast<Int64>(EnumInt(type.Type()))), "Prt_");
  }

  private func NameItem(id: ItemID) -> Uint32 {
    let seed = this.FreeSeed(ItemID.GetTDBID(id), ItemID.GetRngSeed(id));
    ArrayPush(this.m_namedIds, id);
    ArrayPush(this.m_namedSeeds, seed);
    return seed;
  }

  // `seed`, or the next one no unique item of that record is named by; it is
  // taken from now on.
  private func FreeSeed(record: TweakDBID, seed: Uint32) -> Uint32 {
    let free = seed;
    while ArrayContains(this.m_namedKeys, TandemVRecord.NameKey(record, free)) {
      free += 1u;
    }
    ArrayPush(this.m_namedKeys, TandemVRecord.NameKey(record, free));
    return free;
  }

  private static func NameKey(record: TweakDBID, seed: Uint32) -> Uint64 {
    return TDBID.ToNumber(record) * 4294967296ul + Cast<Uint64>(seed);
  }

  // The seed the record knows an item by (a stack: its own).
  private func SeedOf(id: ItemID) -> Uint32 {
    let at = ArrayFindFirst(this.m_namedIds, id);
    return at >= 0 ? this.m_namedSeeds[at] : ItemID.GetRngSeed(id);
  }

  // A stack in one go, its id its record's (its seed the one FromTDBID
  // gives). A unique item one by one, each under an id of its own: one id is
  // one item, whatever the amount asked (docs/research/engine/loot.md
  // §13.482).
  private static func GiveItems(player: ref<GameObject>, record: TweakDBID, seed: Uint32, quantity: Int32) -> Void {
    let transactions = GameInstance.GetTransactionSystem(player.GetGame());
    let stack = ItemID.FromTDBID(record);
    if ItemID.GetRngSeed(stack) == seed {
      transactions.GiveItem(player, stack, quantity);
      return;
    }
    let given = 0;
    while given < quantity {
      transactions.GiveItem(player, ItemID.CreateFromSeedWithOffset(record, seed, 0), 1);
      given += 1;
    }
  }

  // (Of equal mods, several items.)
  private func TakeItems(player: ref<GameObject>, items: array<wref<gameItemData>>, record: TweakDBID, seed: Uint32, quantity: Int32) -> Void {
    let transactions = GameInstance.GetTransactionSystem(player.GetGame());
    let left = quantity;
    for item in items {
      if left > 0 && IsDefined(item) {
        let id = item.GetID();
        if ItemID.GetTDBID(id) == record && this.SeedOf(id) == seed {
          let take = Min(left, item.GetQuantity());
          transactions.RemoveItem(player, id, take);
          left -= take;
        }
      }
    }
  }

  // A vehicle unlocked in our garage, for good.
  private func Unlock(vehicle: TweakDBID) -> Void {
    GameInstance.GetVehicleSystem(this.m_game).EnablePlayerVehicleID(vehicle, true, false);
  }

  // A request to one of the game's scriptable systems.
  private func Queue(system: ref<ScriptableSystem>, request: ref<ScriptableSystemRequest>) -> Void {
    if IsDefined(system) {
      system.QueueRequest(request);
    }
  }

  // One round of the items' restore (vrecord::Restore decides): our V read
  // as it stands, then what is left set the game's own way. Once nothing
  // is left (or after 5 rounds) the giving is done and the save may come.
  // script logic: engine glue: each step of the fix core worked out, made
  // through the game's own systems; the loops only find our items by id.
  private func FixRound(now: Float) -> Void {
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      this.FixDone(now, -1);
      return;
    }
    this.Snapshot(3);
    let steps = TandemWorldOverlay.FixTake(this.m_fixRound == 1);
    this.FindBuilt(player);
    let left = steps - this.KeptLeft() - this.BuiltLeft();
    if this.m_fixRound == 1 {
      this.m_newItems = TandemEvening.NewItems();
    }
    if left == 0 || this.m_fixRound > 7 {
      this.FixDone(now, left);
      return;
    }
    this.FixDevelopment(player);
    let transactions = GameInstance.GetTransactionSystem(this.m_game);
    let money = TandemWorldOverlay.FixMoney();
    if money > 0 {
      transactions.GiveItem(player, MarketSystem.Money(), money);
    } else if money < 0 {
      transactions.RemoveItem(player, MarketSystem.Money(), -money);
    }
    let items: array<wref<gameItemData>>;
    transactions.GetItemList(player, items);
    // Quantities: given by their id (record and seed), taken from ours.
    let i = 0;
    let count = TandemWorldOverlay.FixItemCount();
    while i < count {
      let record = TandemWorldOverlay.FixItemRecord(i);
      let seed = TandemWorldOverlay.FixItemSeed(i);
      let quantity = TandemWorldOverlay.FixItemQuantity(i) - this.BuiltGives(i);
      if quantity > 0 {
        TandemVRecord.GiveItems(player, record, seed, quantity);
      } else {
        this.TakeItems(player, items, record, seed, -quantity);
      }
      i += 1;
    }
    ArrayClear(items);
    transactions.GetItemList(player, items);
    this.NameItems(items);
    // Parts: installed from our backpack, or the slot emptied (the item
    // modification system's own requests).
    let mods = GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"ItemModificationSystem");
    i = 0;
    count = TandemWorldOverlay.FixPartCount();
    while i < count {
      let base = this.Find(items, TandemWorldOverlay.FixPartItem(i), TandemWorldOverlay.FixPartItemSeed(i));
      let partRecord = TandemWorldOverlay.FixPartRecord(i);
      if IsDefined(base) && !ArrayContains(this.m_built, i) {
        if TDBID.IsValid(partRecord) {
          let part = this.Find(items, partRecord, TandemWorldOverlay.FixPartSeed(i));
          if IsDefined(part) {
            let install = new InstallItemPart();
            install.Set(player, base.GetID(), part.GetID(), TandemWorldOverlay.FixPartSlot(i));
            this.Queue(mods, install);
          }
        } else {
          let remove = new RemoveItemPart();
          remove.Set(player, base.GetID(), TandemWorldOverlay.FixPartSlot(i));
          this.Queue(mods, remove);
        }
      }
      i += 1;
    }
    // Stats: a saved modifier makes each read as it did (the way the game's
    // own scripts set an item's tier, upgrades and level).
    let statsSystem = GameInstance.GetStatsSystem(this.m_game);
    i = 0;
    count = TandemWorldOverlay.FixStatCount();
    while i < count {
      let item = this.Find(items, TandemWorldOverlay.FixStatItem(i), TandemWorldOverlay.FixStatItemSeed(i));
      let statNumber = TandemWorldOverlay.FixStatType(i);
      if IsDefined(item) && !ArrayContains(this.m_kept, this.KeptKey(item, statNumber)) {
        this.SetStat(statsSystem, item, statNumber, TandemWorldOverlay.FixStatValue(i));
      }
      i += 1;
    }
    // The loadout: the equipment system's requests, slot by slot.
    let equipment = EquipmentSystem.GetInstance(player);
    i = 0;
    count = TandemWorldOverlay.FixSlotCount();
    while i < count {
      let words = StrSplit(TandemWorldOverlay.FixSlotName(i), " ");
      let record = TandemWorldOverlay.FixSlotRecord(i);
      if ArraySize(words) == 2 {
        let index = StringToInt(words[1]);
        if TDBID.IsValid(record) {
          let item = this.Find(items, record, TandemWorldOverlay.FixSlotSeed(i));
          if IsDefined(item) {
            let equip = new EquipRequest();
            equip.owner = player;
            equip.itemID = item.GetID();
            equip.slotIndex = index;
            equip.addToInventory = false;
            this.Queue(equipment, equip);
          }
        } else {
          let unequip = new UnequipRequest();
          unequip.owner = player;
          let area = StringToInt(words[0]);
          unequip.areaType = IntEnum<gamedataEquipmentArea>(area);
          unequip.slotIndex = index;
          this.Queue(equipment, unequip);
        }
      }
      i += 1;
    }
    // The garage: the game's own unlock (Codeware's by-record form, as
    // Garage.reds).
    i = 0;
    count = TandemWorldOverlay.FixVehicleCount();
    while i < count {
      this.Unlock(TandemWorldOverlay.FixVehicle(i));
      i += 1;
    }
    // The V's own boosted stats: a saved modifier of what each lacks, as
    // the game's own shards add theirs (PlayerPuppet.OnStatusEffectApplied).
    i = 0;
    count = TandemWorldOverlay.FixBoostCount();
    while i < count {
      let boosted = TandemWorldOverlay.FixBoostStat(i);
      let more = TandemWorldOverlay.FixBoostValue(i);
      if boosted >= 0 && more > 0.0 {
        statsSystem.AddSavedModifier(Cast<StatsObjectID>(player.GetEntityID()), RPGManager.CreateStatModifier(IntEnum<gamedataStatType>(boosted), gameStatModifierType.Additive, more));
      }
      i += 1;
    }
    // What it used for good in the session: once more, as the game does.
    this.Used().Give(this.m_game, player);
    // Crafting specs: the crafting system's own request.
    let crafting = CraftingSystem.GetInstance(this.m_game);
    i = 0;
    count = TandemWorldOverlay.FixRecipeCount();
    while i < count {
      let learn = new AddRecipeRequest();
      learn.owner = player;
      learn.amount = 1;
      learn.recipe = TandemWorldOverlay.FixRecipe(i);
      this.Queue(crafting, learn);
      i += 1;
    }
    TandemNative.Log(s"home: our V's gains, round \(this.m_fixRound): \(TandemWorldOverlay.FixCount(0)) XP kinds, \(TandemWorldOverlay.FixCount(1)) perks, \(TandemWorldOverlay.FixCount(2)) attributes, \(TandemWorldOverlay.FixCount(3)) point kinds, money \(TandemWorldOverlay.FixMoney()), \(TandemWorldOverlay.FixItemCount()) quantities, \(TandemWorldOverlay.FixPartCount()) parts, \(TandemWorldOverlay.FixStatCount()) stats, \(TandemWorldOverlay.FixSlotCount()) slots, \(TandemWorldOverlay.FixRecipeCount()) specs, \(TandemWorldOverlay.FixVehicleCount()) vehicles, \(TandemWorldOverlay.FixBoostCount()) boosts, \(TandemUsedForGood.Left()) used for good");
    this.m_fixRound += 1;
    this.m_fixAt = now + 1.0;
  }

  // What the development lacks, read back after the giving: XP (the
  // development system's AddExperience), unspent points (as the game's
  // rewards add them), then perks and attributes bought (its requests, after
  // the XP's level-ups in its queue).
  // script logic: engine glue: one game request per step core worked out;
  // the loops only repeat a purchase per level or point.
  private func FixDevelopment(player: ref<PlayerPuppet>) -> Void {
    let dev = GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"PlayerDevelopmentSystem") as PlayerDevelopmentSystem;
    if !IsDefined(dev) {
      return;
    }
    let data = PlayerDevelopmentSystem.GetData(player);
    if !IsDefined(data) {
      return;
    }
    let i = 0;
    let count = TandemWorldOverlay.FixCount(0);
    while i < count {
      let prof = StringToInt(TandemWorldOverlay.FixName(0, i));
      let request = new AddExperience();
      request.Set(player, TandemWorldOverlay.FixAmount(0, i), IntEnum<gamedataProficiencyType>(prof), false);
      dev.QueueRequest(request);
      i += 1;
    }
    i = 0;
    count = TandemWorldOverlay.FixCount(3);
    while i < count {
      let name = TandemWorldOverlay.FixName(3, i);
      let type = gamedataDevelopmentPointType.Primary;
      if Equals(name, "Attribute") {
        type = gamedataDevelopmentPointType.Attribute;
      } else if Equals(name, "Espionage") {
        type = gamedataDevelopmentPointType.Espionage;
      }
      data.AddDevelopmentPoints(TandemWorldOverlay.FixAmount(3, i), type);
      i += 1;
    }
    i = 0;
    count = TandemWorldOverlay.FixCount(2);
    while i < count {
      let number = StringToInt(TandemWorldOverlay.FixName(2, i));
      let stat = IntEnum<gamedataStatType>(number);
      let have = Cast<Int32>(data.GetAttributeValue(stat));
      let points = TandemWorldOverlay.FixAmount(2, i);
      while have < points {
        let request = new BuyAttribute();
        request.Set(player, stat);
        dev.QueueRequest(request);
        have += 1;
      }
      i += 1;
    }
    i = 0;
    count = TandemWorldOverlay.FixCount(1);
    while i < count {
      let number = StringToInt(TandemWorldOverlay.FixName(1, i));
      let perk = IntEnum<gamedataNewPerkType>(number);
      let have = data.IsNewPerkBought(perk);
      let level = TandemWorldOverlay.FixAmount(1, i);
      while have < level {
        let request = new BuyNewPerk();
        request.Set(player, perk);
        dev.QueueRequest(request);
        have += 1;
      }
      i += 1;
    }
  }

  // One item stat set to what it must read, as the game's own scripts set
  // an item's tier, upgrades and level: a saved modifier of the
  // difference. Tried first as a modifier that is not saved: one that
  // does not move the read is taken back and never saved (seven saved +1
  // stayed on a worn Gen_Misc item whose Quality never moved,
  // hostworld-leave 2026-12-23). A Gen_Misc item's Quality refused
  // (Kept) is set aside.
  private func SetStat(statsSystem: ref<StatsSystem>, item: wref<gameItemData>, statNumber: Int32, wanted: Float) -> Void {
    let stat = IntEnum<gamedataStatType>(statNumber);
    let before = item.GetStatValueByType(stat);
    let delta = wanted - before;
    if AbsF(delta) <= 0.0001 {
      return;
    }
    let id = item.GetStatsObjectID();
    let moved = this.Probe(statsSystem, item, stat, delta);
    let record = ItemID.GetTDBID(item.GetID());
    let step = this.StepFor(statsSystem, item, stat, delta, moved);
    if step == 0.0 && this.Cleared(statsSystem, item, stat, wanted) {
      return;
    }
    if step != 0.0 {
      statsSystem.AddSavedModifier(id, RPGManager.CreateStatModifier(stat, gameStatModifierType.Additive, step));
      TandemNative.LogDebug(s"home: round \(this.m_fixRound): item \(TandemNames.Of(record)) stat \(statNumber): \(FloatToStringPrec(before, 4)) to \(FloatToStringPrec(item.GetStatValueByType(stat), 4)) (wants \(FloatToStringPrec(wanted, 4)))");
      return;
    }
    let what = s"item \(TandemNames.Of(record)) seed \(ItemID.GetRngSeed(item.GetID())), type \(EnumValueToString("gamedataItemType", Cast<Int64>(EnumInt(item.GetItemType())))), stat \(EnumValueToString("gamedataStatType", Cast<Int64>(statNumber))): reads \(FloatToStringPrec(before, 4)), wants \(FloatToStringPrec(wanted, 4)), a modifier of \(FloatToStringPrec(delta, 4)) moved it \(FloatToStringPrec(moved, 4))";
    if TandemVRecord.Kept(item, statNumber) {
      ArrayPush(this.m_kept, this.KeptKey(item, statNumber));
      TandemNative.Log(s"home: the game keeps this stat as it is (\(what)): set aside, never saved");
    } else {
      TandemNative.Log(s"home: a stat the game did not take (\(what)): not saved");
    }
  }

  // How far a modifier of `delta` moves what the item reads; taken off again.
  private func Probe(statsSystem: ref<StatsSystem>, item: wref<gameItemData>, stat: gamedataStatType, delta: Float) -> Float {
    let id = item.GetStatsObjectID();
    let before = item.GetStatValueByType(stat);
    let probe = RPGManager.CreateStatModifier(stat, gameStatModifierType.Additive, delta);
    statsSystem.AddModifier(id, probe);
    let moved = item.GetStatValueByType(stat) - before;
    statsSystem.RemoveModifier(id, probe);
    return moved;
  }

  // The modifier with which the read moves by `delta`, `moved` being what one of
  // `delta` itself does. An item's LootLevel is its level times a share of its
  // own (NPCWeaponDropRandomizer, an AdditiveMultiplier: PlayerPuppet, final.reds):
  // 11.9633 more moved a katana's by 4.6168, and it takes 31, the level it was
  // found at (2027-01-01). 0.0: none.
  private func StepFor(statsSystem: ref<StatsSystem>, item: wref<gameItemData>, stat: gamedataStatType, delta: Float, moved: Float) -> Float {
    let share = moved / delta;
    if NotEquals(stat, gamedataStatType.Quality) && share > 0.05 && AbsF(moved - delta) > 0.0001 {
      let step = delta / share;
      if AbsF(this.Probe(statsSystem, item, stat, step) - delta) <= AbsF(delta) * 0.001 {
        return step;
      }
    }
    return TandemVRecord.Took(moved, delta) ? delta : this.StepPast(statsSystem, item, stat, delta);
  }

  // A PowerLevel of 0 is one with no modifier at all: the game takes them off an
  // item it scales to its V (TryScaleItemToPlayer, final.reds), a given one comes
  // with 1, and no modifier moves that lower. Off, then, as the game does.
  private func Cleared(statsSystem: ref<StatsSystem>, item: wref<gameItemData>, stat: gamedataStatType, wanted: Float) -> Bool {
    if NotEquals(stat, gamedataStatType.PowerLevel) || wanted != 0.0 {
      return false;
    }
    statsSystem.RemoveAllModifiers(item.GetStatsObjectID(), stat, true);
    return AbsF(item.GetStatValueByType(stat)) <= 0.0001;
  }

  // ---- parts an item is built with ----
  // A weapon the game makes comes with its factory parts (its record's
  // slotPartListPreset: a receiver, a grip, a magazine), their seeds its own.
  // The session's weapon had the same with other seeds: nothing is lost, and the
  // swap is refused (a receiver, a grip) or leaves the slot empty (a magazine).
  // Neither given, fitted nor counted.

  // The part steps of FixTake's answer that are such.
  private func FindBuilt(player: ref<GameObject>) -> Void {
    ArrayClear(this.m_built);
    let items: array<wref<gameItemData>>;
    GameInstance.GetTransactionSystem(this.m_game).GetItemList(player, items);
    let i = 0;
    let count = TandemWorldOverlay.FixPartCount();
    while i < count {
      let item = this.Find(items, TandemWorldOverlay.FixPartItem(i), TandemWorldOverlay.FixPartItemSeed(i));
      let part = TandemWorldOverlay.FixPartRecord(i);
      let slot = TandemWorldOverlay.FixPartSlot(i);
      if IsDefined(item) && TDBID.IsValid(part) && TandemVRecord.PartIn(item, slot) == part && TandemVRecord.BuiltWith(TandemWorldOverlay.FixPartItem(i), slot, part) {
        ArrayPush(this.m_built, i);
      }
      i += 1;
    }
  }

  // The record of the part in an item's slot (none: empty).
  public static func PartIn(item: wref<gameItemData>, slot: TweakDBID) -> TweakDBID {
    if !item.HasPartInSlot(slot) {
      return TDBID.None();
    }
    let part: InnerItemData; // assigned on every path
    item.GetItemPart(part, slot);
    return ItemID.GetTDBID(InnerItemData.GetItemID(part));
  }

  // Whether the game builds `item` with `part` in `slot`.
  public static func BuiltWith(item: TweakDBID, slot: TweakDBID, part: TweakDBID) -> Bool {
    let record = TweakDBInterface.GetItemRecord(item);
    if !IsDefined(record) {
      return false;
    }
    let presets: array<wref<SlotItemPartPreset_Record>>;
    record.SlotPartListPreset(presets);
    for preset in presets {
      let place = preset.Slot();
      let own = preset.ItemPartPreset();
      if IsDefined(place) && IsDefined(own) && place.GetID() == slot && own.GetID() == part {
        return true;
      }
    }
    return false;
  }

  // How many of the quantity step `i` core asks for such parts alone.
  private func BuiltGives(i: Int32) -> Int32 {
    let gives = 0;
    for at in this.m_built {
      if TandemWorldOverlay.FixPartRecord(at) == TandemWorldOverlay.FixItemRecord(i) && TandemWorldOverlay.FixPartSeed(at) == TandemWorldOverlay.FixItemSeed(i) {
        gives += 1;
      }
    }
    return Max(Min(gives, TandemWorldOverlay.FixItemQuantity(i)), 0);
  }

  // How many of FixTake's steps are such parts, and quantities of nothing else.
  private func BuiltLeft() -> Int32 {
    return ArraySize(this.m_built) + this.BuiltGiven();
  }

  private func BuiltGiven() -> Int32 {
    let steps = 0;
    let i = 0;
    let count = ArraySize(this.m_built) > 0 ? TandemWorldOverlay.FixItemCount() : 0;
    while i < count {
      if this.BuiltGives(i) != 0 && this.BuiltGives(i) == TandemWorldOverlay.FixItemQuantity(i) {
        steps += 1;
      }
      i += 1;
    }
    return steps;
  }

  // A Quality the game's own sum holds past what it lets show, by some tiers
  // (an iconic's half its upgrades, which SetIconicWeaponsTier, final.reds,
  // takes off as it comes into a pack and this giving does not): the step, more
  // tiers of `delta`'s way, with which it reads as wanted. 0.0: none, the game
  // keeps it.
  private func StepPast(statsSystem: ref<StatsSystem>, item: wref<gameItemData>, stat: gamedataStatType, delta: Float) -> Float {
    if NotEquals(stat, gamedataStatType.Quality) {
      return 0.0;
    }
    let more = 1;
    while more <= 5 {
      let step = delta + (delta > 0.0 ? Cast<Float>(more) : -Cast<Float>(more));
      if AbsF(this.Probe(statsSystem, item, stat, step) - delta) <= 0.0001 {
        return step;
      }
      more += 1;
    }
    return 0.0;
  }

  // Whether a modifier of `delta` moved the read by about that much (half
  // of it at least).
  public static func Took(moved: Float, delta: Float) -> Bool {
    return AbsF(moved - delta) <= AbsF(delta) * 0.5;
  }

  // A stat the game does not let a modifier move may be set aside only if
  // it is the Quality of a Gen_Misc item (a worn one, 3 at home and 4 at
  // the leave, hostworld-leave 2026-12-23). Any other stat, and weapons,
  // clothes, cyberware and the rest, stay compared: refused there, the
  // step stays left (`v record failed`).
  public static func Kept(item: wref<gameItemData>, statNumber: Int32) -> Bool {
    return Equals(item.GetItemType(), gamedataItemType.Gen_Misc) && statNumber == EnumInt(gamedataStatType.Quality);
  }

  private func KeptKey(item: wref<gameItemData>, statNumber: Int32) -> String {
    let id = item.GetID();
    return s"\(TDBID.ToNumber(ItemID.GetTDBID(id))) \(this.SeedOf(id)) \(statNumber)";
  }

  // How many of FixTake's steps are stats set aside (Kept).
  private func KeptLeft() -> Int32 {
    if ArraySize(this.m_kept) == 0 {
      return 0;
    }
    let player = GetPlayer(this.m_game);
    let items: array<wref<gameItemData>>;
    GameInstance.GetTransactionSystem(this.m_game).GetItemList(player, items);
    let kept = 0;
    let i = 0;
    let count = TandemWorldOverlay.FixStatCount();
    while i < count {
      let item = this.Find(items, TandemWorldOverlay.FixStatItem(i), TandemWorldOverlay.FixStatItemSeed(i));
      if IsDefined(item) && ArrayContains(this.m_kept, this.KeptKey(item, TandemWorldOverlay.FixStatType(i))) {
        kept += 1;
      }
      i += 1;
    }
    return kept;
  }

  // Each item stat still not as the record wants it (FixTake's last
  // answer): the item, the stat, what it must read and what it reads.
  private func SayStatsLeft() -> Void {
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    let items: array<wref<gameItemData>>;
    GameInstance.GetTransactionSystem(this.m_game).GetItemList(player, items);
    let i = 0;
    let count = TandemWorldOverlay.FixStatCount();
    while i < count {
      let record = TandemWorldOverlay.FixStatItem(i);
      let seed = TandemWorldOverlay.FixStatItemSeed(i);
      let item = this.Find(items, record, seed);
      let stat = IntEnum<gamedataStatType>(TandemWorldOverlay.FixStatType(i));
      let read = IsDefined(item) ? FloatToStringPrec(item.GetStatValueByType(stat), 4) : "no item";
      TandemNative.Log(s"home: left: item \(TandemNames.Of(record)) seed \(seed), stat \(EnumValueToString("gamedataStatType", Cast<Int64>(EnumInt(stat)))) (\(EnumInt(stat))): wants \(FloatToStringPrec(TandemWorldOverlay.FixStatValue(i), 4)), reads \(read)");
      i += 1;
    }
  }

  // What the item of part step `i` has in that slot now.
  private func HasThere(i: Int32) -> String {
    let items: array<wref<gameItemData>>;
    GameInstance.GetTransactionSystem(this.m_game).GetItemList(GetPlayer(this.m_game), items);
    let item = this.Find(items, TandemWorldOverlay.FixPartItem(i), TandemWorldOverlay.FixPartItemSeed(i));
    let part = IsDefined(item) ? TandemVRecord.PartIn(item, TandemWorldOverlay.FixPartSlot(i)) : TDBID.None();
    return TDBID.IsValid(part) ? s"has \(TandemNames.Of(part))" : "has none";
  }

  // The items not as the record wants them, by name: each is on its own, the
  // others and the boosts are given all the same.
  // script logic: engine glue: a line per step core still has.
  private func SayItemsLeft() -> Void {
    let i = 0;
    while i < TandemWorldOverlay.FixItemCount() {
      let more = TandemWorldOverlay.FixItemQuantity(i) - this.BuiltGives(i);
      if more != 0 {
        TandemNative.Log(s"home: left: \(TandemNames.Of(TandemWorldOverlay.FixItemRecord(i))) seed \(TandemWorldOverlay.FixItemSeed(i)): \(more) more or less");
      }
      i += 1;
    }
    i = 0;
    while i < TandemWorldOverlay.FixPartCount() {
      if !ArrayContains(this.m_built, i) {
        TandemNative.Log(s"home: left: \(TandemNames.Of(TandemWorldOverlay.FixPartItem(i))) seed \(TandemWorldOverlay.FixPartItemSeed(i)): its part \(TandemNames.Of(TandemWorldOverlay.FixPartRecord(i))) in \(TandemNames.Of(TandemWorldOverlay.FixPartSlot(i))); \(this.HasThere(i))");
      }
      i += 1;
    }
    i = 0;
    while i < TandemWorldOverlay.FixSlotCount() {
      TandemNative.Log(s"home: left: slot \(TandemWorldOverlay.FixSlotName(i)): \(TandemNames.Of(TandemWorldOverlay.FixSlotRecord(i)))");
      i += 1;
    }
  }

  // Home, all given and saved: and the way back. The session's end was said
  // a tenth of a second before our own save's loading screen (0.08 to 0.29 s
  // in five logs, then 21 to 29 s of it): here is where a player whose
  // connection dropped can read it. Twelve seconds: two sentences.
  public static func SayHome(game: GameInstance) -> Void {
    let host = TandemVRecord.LastHost();
    // (sessionrules::EndOf: 0 we left, 1 the connection was lost, 2 the host
    // ended it.)
    let keys = ["HostWorld-HomeFrom", "HostWorld-HomeLost", "HostWorld-HomeEnded"];
    TandemText.NoticeAs(game, SimpleMessageType.Neutral, 12.0, StrLen(host) > 0 ? keys[TandemSessionRules.LastEnd()] : "HostWorld-Home", host);
  }

  // The host our V was last welcomed by ("": none, or no name).
  private static func LastHost() -> String {
    let recent = TandemNative.RecentHosts();
    return ArraySize(recent) > 0 ? recent[0].name : "";
  }

  private func SayEvening() -> Void {
    if !IsDefined(this.m_before) {
      return;
    }
    let now = TandemEvening.Read(GetPlayer(this.m_game));
    now.items = this.m_newItems;
    now.Say(this.m_game, this.m_before, TandemVRecord.LastHost());
    this.m_before = null;
  }

  // The player is told here what is left out: the registry's own notice is
  // drawn in a session only (System.reds' tick), and this is after it. With
  // the capacity booster's slot left, core gave no boost (vrecord::BoostsLast).
  // The booster goes by the game's own name for it, in the player's language.
  private func SayLeft() -> Void {
    let booster = s"\(EnumInt(gamedataEquipmentArea.SystemReplacementCW)) ";
    let key = "HostWorld-HomePart";
    let name = "";
    let item = TweakDBInterface.GetItemRecord(t"Items.CapacityBoosterUncommon");
    if IsDefined(item) {
      name = GetLocalizedTextByKey(item.DisplayName());
    }
    let i = 0;
    while i < TandemWorldOverlay.FixSlotCount() {
      if StrLen(name) > 0 && StrBeginsWith(TandemWorldOverlay.FixSlotName(i), booster) {
        key = "HostWorld-HomeBooster";
      }
      i += 1;
    }
    TandemText.NoticeAs(this.m_game, SimpleMessageType.Negative, 10.0, key, name);
  }

  // The items' restore is over: `left` steps not made (-1: no V).
  private func FixDone(now: Float, left: Int32) -> Void {
    // (Core counts a built-in part of ours as given: BuiltGives.)
    let again = TandemWorldOverlay.FixAgain() - (ArraySize(this.m_built) - this.BuiltGiven());
    if again > 0 {
      TandemNative.Log(s"home: \(again) item(s) of the record given once and gone from the pack since: not given again");
    }
    if left == 0 {
      TandemNative.Log(s"home: our V's gains and items are as the session left them (after \(this.m_fixRound - 1) round(s))");
    } else if left < 0 {
      TandemDegraded.Fallback("v record failed", "no V to give the items to");
    } else {
      TandemNative.Log(s"home: \(left) step(s) of the session's gains could not be made");
      this.SayStatsLeft();
      this.SayItemsLeft();
      TandemDegraded.Fallback("v record failed", s"\(left) step(s) of the session's gains could not be made");
      this.SayLeft();
    }
    this.m_left = Max(left, 0);
    this.m_fixRound = 0;
    this.m_given = true;
    this.m_givenAt = now;
    this.GiveUnlock();
    this.m_gave = left >= 0;
    if left >= 0 {
      // The V in memory holds the gains; the next save says so in its own
      // stamps (taken, nothing owed), and its word applies the record.
      this.m_savedAny = false;
      let took = TandemWorldOverlay.RecordGiven();
      let story = this.m_story;
      if took != 0ul && IsDefined(story) {
        story.RecordStamps(0ul, took);
        story.KeepTrades();
      }
    }
  }

  // No save of the game while the rounds run: a save would hold half the
  // gains (and a V unlike the record's baseline or its end).
  private func GiveLock() -> Void {
    if !this.m_giveLock {
      this.m_giveLock = true;
      SaveLocksManager.RequestSaveLockAdd(this.m_game, n"tandem-home");
    }
  }

  private func GiveUnlock() -> Void {
    if this.m_giveLock {
      this.m_giveLock = false;
      SaveLocksManager.RequestSaveLockRemove(this.m_game, n"tandem-home");
    }
  }

  // The V's own stats the game raises for good by a saved modifier on V
  // (PlayerPuppet.OnStatusEffectApplied: a cyberware capacity shard adds
  // to Humanity). Not CarryCapacity, which its shard raises the same way:
  // a booster raises it for a time too, and the read cannot tell them
  // apart: its shards are counted instead (UsedForGood.reds).
  public static func OwnStats() -> array<gamedataStatType> {
    return [gamedataStatType.Humanity];
  }

  // Our V's tier 1 into snapshot `which` (0 baseline, 1 now, 2 as loaded,
  // 3 on the trip home). Its unique items' own state: read whole for 0 and
  // 3, a few a tick for 1 (Tick), not for 2 (the match never reads it);
  // its specs, loadout, vehicles and boosted stats: for all but 2.
  // script logic: engine glue: reads of the game's systems passed to core
  // as they are (vrecord::Snapshot); the tests are which reads a snapshot
  // takes and whether a value exists to pass.
  private func Snapshot(which: Int32) -> Void {
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    TandemWorldOverlay.SnapClear(which);
    this.SnapshotDevelopment(which, player);
    this.SnapshotItems(which, player);
    this.Used().Snap(which, player);
    if which == 1 {
      // The ledger as it stands, given back with the rest.
      TandemWorldOverlay.RecordLedgerClear();
      let words = TandemStory.CarryWords();
      for word in words {
        TandemWorldOverlay.RecordLedger(s"\(Cast<Int64>(word / 4294967296ul)) \(Cast<Int64>(word % 4294967296ul))");
      }
    }
  }

  // Our V's XP of one kind as the game counts it: the curve's XP of each
  // level it reached (from level L - 1 to L: the curve at L, as
  // PlayerDevelopmentData.GetExperienceForNextLevel reads it) and the XP
  // into the level it is at; -1: no such proficiency. Not the
  // development's GetTotalProfExperience: that is the XP of every level to
  // the top, the same whatever V earned (the trip home carried no XP,
  // 2026-11-30).
  // script logic: engine glue: the game's curve read level by level.
  public static func XpOf(player: ref<PlayerPuppet>, kind: gamedataProficiencyType) -> Int32 {
    let data = PlayerDevelopmentSystem.GetData(player);
    if !IsDefined(data) {
      return -1;
    }
    let level = data.GetProficiencyLevel(kind);
    if level < 0 {
      return -1;
    }
    let total = data.GetCurrentLevelProficiencyExp(kind);
    let record = RPGManager.GetProficiencyRecord(kind);
    if !IsDefined(record) {
      return total;
    }
    let curveSet = record.CurveSetName();
    let column = record.CurveName();
    if !IsNameValid(curveSet) || !IsNameValid(column) {
      return total;
    }
    let curves = GameInstance.GetStatsDataSystem(player.GetGame());
    let i = 1;
    while i <= level {
      total += Cast<Int32>(curves.GetValueFromCurve(curveSet, Cast<Float>(i), column));
      i += 1;
    }
    return total;
  }

  public static func XpKinds() -> array<gamedataProficiencyType> {
    return [gamedataProficiencyType.Level, gamedataProficiencyType.StreetCred, gamedataProficiencyType.CoolSkill, gamedataProficiencyType.IntelligenceSkill, gamedataProficiencyType.ReflexesSkill, gamedataProficiencyType.StrengthSkill, gamedataProficiencyType.TechnicalAbilitySkill, gamedataProficiencyType.Espionage];
  }

  // Its XP, perks and attributes.
  private func SnapshotDevelopment(which: Int32, player: ref<PlayerPuppet>) -> Void {
    let dev = PlayerDevelopmentSystem.GetInstance(player);
    let profs = TandemVRecord.XpKinds();
    for prof in profs {
      TandemWorldOverlay.SnapXp(which, IntToString(EnumInt(prof)), TandemVRecord.XpOf(player, prof));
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
      // By name: core counts a perk level's "Primary" point, an attribute's
      // "Attribute" one.
      TandemWorldOverlay.SnapPoints(which, "Primary", data.GetDevPoints(gamedataDevelopmentPointType.Primary));
      TandemWorldOverlay.SnapPoints(which, "Attribute", data.GetDevPoints(gamedataDevelopmentPointType.Attribute));
      TandemWorldOverlay.SnapPoints(which, "Espionage", data.GetDevPoints(gamedataDevelopmentPointType.Espionage));
    }
  }

  // Its money and items, their own state, its crafting specs and loadout.
  // script logic: engine glue: reads passed to core as they are; the tests
  // are which reads a snapshot takes and whether a value exists to pass.
  private func SnapshotItems(which: Int32, player: ref<PlayerPuppet>) -> Void {
    let transactions = GameInstance.GetTransactionSystem(this.m_game);
    TandemWorldOverlay.SnapMoney(which, transactions.GetItemQuantity(player, MarketSystem.Money()));
    let items: array<wref<gameItemData>>;
    transactions.GetItemList(player, items);
    this.NameItems(items);
    let money = MarketSystem.Money();
    let moneyRecord = ItemID.GetTDBID(money);
    if which == 1 {
      ArrayClear(this.m_dataItems);
      this.m_dataNext = 0;
    }
    // The V now, in a session: the host's quest props it holds (Story.reds,
    // session items) are not its gains. The leave takes them back out, but
    // our own save loads then, and the record gave them to it: counted out
    // here, by record, as many as were noted (2026-12-13, read offline).
    let props: array<TweakDBID>;
    let left: array<Int32>;
    if which == 1 && IsDefined(this.m_story) {
      props = this.m_story.SessionItemRecords();
      left = this.m_story.SessionItemCounts();
    }
    // And what a locker filled before the session gave back (Lockers).
    if which == 1 {
      this.m_outLeft = this.m_outCount;
    }
    for item in items {
      if IsDefined(item) {
        let id = item.GetID();
        let record = ItemID.GetTDBID(id);
        let quantity = item.GetQuantity();
        let prop = ArrayFindFirst(props, record);
        if prop >= 0 && left[prop] > 0 {
          let held = Min(quantity, left[prop]);
          left[prop] -= held;
          quantity -= held;
        }
        if which == 1 {
          quantity -= this.TakeOut(record, ItemID.GetRngSeed(id), quantity);
        }
        if record != moneyRecord && quantity > 0 {
          TandemWorldOverlay.SnapItem(which, record, this.SeedOf(id), quantity);
          if Equals(ItemID.GetStructure(id), gamedataItemStructure.Unique) {
            // (One our V just gained: with this write. Its state read after it, a
            // crash before the next brought home a plain one.)
            if which == 0 || which == 3 || which == 1 && ArrayContains(this.m_cameSince, id) {
              this.ReadData(which, item);
            } else if which == 1 {
              ArrayPush(this.m_dataItems, item);
            }
          }
        }
      }
    }
    // The V now: what our V handed to a security locker in the session is
    // still its own (Lockers).
    if which == 1 {
      this.ReadLockers();
      let i = 0;
      let held = ArraySize(this.m_heldRecord);
      while i < held {
        // (handed in again after it came back from a locker of before: still
        // that locker's at home)
        let count = this.m_heldCount[i] - this.TakeOut(this.m_heldRecord[i], this.m_heldSeed[i], this.m_heldCount[i]);
        if count > 0 {
          let data = this.m_held[i];
          let seed = this.m_heldSeed[i];
          if IsDefined(data) && Equals(ItemID.GetStructure(data.GetID()), gamedataItemStructure.Unique) {
            seed = TandemVRecord.HasState(data.GetID()) ? this.NameItem(data.GetID()) : seed;
            ArrayPush(this.m_dataItems, data);
          }
          TandemWorldOverlay.SnapItem(which, this.m_heldRecord[i], seed, count);
        }
        i += 1;
      }
      this.SnapStored();
      this.SnapHeld();
      this.KeptInLockers();
    }
    if which != 2 {
      let vehicles = TandemGarage.Unlocked(this.m_game);
      for vehicle in vehicles {
        TandemWorldOverlay.SnapVehicle(which, vehicle);
      }
      let statsSystem = GameInstance.GetStatsSystem(this.m_game);
      let boosts = TandemVRecord.OwnStats();
      for boost in boosts {
        TandemWorldOverlay.SnapBoost(which, EnumInt(boost), statsSystem.GetStatValue(Cast<StatsObjectID>(player.GetEntityID()), boost));
      }
      let crafting = CraftingSystem.GetInstance(this.m_game);
      let book = IsDefined(crafting) ? crafting.GetPlayerCraftBook() : null;
      if IsDefined(book) {
        let recipes = book.TandemKnownRecipes();
        for recipe in recipes {
          TandemWorldOverlay.SnapRecipe(which, recipe);
        }
      }
      let system = EquipmentSystem.GetInstance(player);
      let equipment = IsDefined(system) ? system.GetPlayerData(player) : null;
      if IsDefined(equipment) {
        let areas = equipment.TandemEquipAreas();
        for area in areas {
          if TandemVRecord.KeptArea(area.areaType) {
            let slots = area.equipSlots;
            let index = 0;
            let size = ArraySize(slots);
            while index < size {
              let id = slots[index].itemID;
              if ItemID.IsValid(id) {
                TandemWorldOverlay.SnapSlot(which, s"\(EnumInt(area.areaType)) \(index)", ItemID.GetTDBID(id), this.SeedOf(id));
              }
              index += 1;
            }
          }
        }
      }
    }
  }

  // The V now: what our V holds out of its inventory for a trade's table
  // (Trade.reds: taken as it agreed, until the host's word) is still its
  // own. Our game ending before that word (a crash) comes home with it, as
  // the trade, never committed without our agreement's word, closes for
  // the other side (trade.md, "Integrity"). Each item with the stats and
  // parts the table carries.
  private func SnapHeld() -> Void {
    let count = TandemTrade.TradeItemCount(4);
    let i = 0;
    while i < count {
      let item = TandemTrade.TradeItemAt(4, i);
      // A stack travels with seed 0; our inventory, which the rest of the
      // snapshot read, keeps it under its id's own seed (FromTDBID's), as
      // GiveBack makes it again: counted under that one, the same stack.
      let seed = ItemID.GetRngSeed(TandemTradeTable.IdOf(item.record, item.seed));
      // (One taken back from a locker of before: that locker's at home.)
      let quantity = item.quantity - this.TakeOut(item.record, seed, item.quantity);
      if item.seed != 0u && quantity > 0 {
        seed = this.FreeSeed(item.record, item.seed);
      }
      if quantity > 0 {
        TandemWorldOverlay.SnapItem(1, item.record, seed, quantity);
      }
      if item.seed != 0u {
        TandemWorldOverlay.SnapItemData(1, item.record, seed);
        let s = 0;
        while s < item.stats {
          let stat = TandemTrade.TradeStatAt(4, i, s);
          TandemWorldOverlay.SnapItemStat(1, item.record, seed, stat.stat, stat.value);
          s += 1;
        }
        let p = 0;
        while p < item.parts {
          let part = TandemTrade.TradePartAt(4, i, p);
          TandemWorldOverlay.SnapItemPart(1, item.record, seed, part.slot, part.record, part.seed);
          p += 1;
        }
      }
      i += 1;
    }
    let money = TandemTrade.TradeMoney(4);
    if money > 0 {
      let player = GetPlayer(this.m_game);
      TandemWorldOverlay.SnapMoney(1, GameInstance.GetTransactionSystem(this.m_game).GetItemQuantity(player, MarketSystem.Money()) + money);
    }
  }

  // What a locker filled before the session gave back and our V no longer
  // has (sold, dropped, traded: what the snapshot had left to count out):
  // our save's locker still holds it, so the record tells home to take it
  // out of that locker (Story.reds TakeFromLockers), else it would be both
  // gone and kept (until 2026-12-15).
  private func KeptInLockers() -> Void {
    TandemWorldOverlay.RecordLockerClear();
    let i = 0;
    let size = Min(ArraySize(this.m_outLocker), ArraySize(this.m_outLeft));
    while i < size {
      if this.m_outLeft[i] > 0 {
        TandemWorldOverlay.RecordLocker(this.m_outLocker[i], this.m_outRecord[i], this.m_outSeed[i], this.m_outLeft[i]);
      }
      i += 1;
    }
  }

  // ---- security lockers (Lockers) ----
  // A club's or a venue's security locker takes our V's weapons and quick
  // slot items into its own inventory (DisarmComponent.DisarmOwner) until
  // our V takes them back (ArmOwner: all it holds). In the host's world
  // that locker is our own world's, never in the record: handed in, they
  // were taken from our V at home if the session ended (a leave, the host
  // gone, a crash) before they came back. So while the record is in force
  // what a locker our V handed them to holds is counted as our V's. A
  // deposit made before the session (our own save's locker, which still
  // holds it at home) taken back in the host's world is counted out of the
  // V now instead (what the locker held as our V asked, its wrap's read:
  // given at home too, it was there twice until 2026-12-14).
  private func LockerUsed(locker: EntityID, handIn: Bool) -> Void {
    let object = GameInstance.FindEntityByID(this.m_game, locker) as SecurityLocker;
    let i = ArrayFindFirst(this.m_lockers, locker);
    if handIn {
      if i < 0 && TandemWorldOverlay.StorageLocked() {
        ArrayPush(this.m_lockers, locker);
        ArrayPush(this.m_lockerBack, false);
        TandemNative.Log(s"v record: our weapons go to security locker \(TandemNative.EntityHex(locker)): still our V's in its record");
      } else if i >= 0 {
        this.m_lockerBack[i] = false;
      }
    } else if i >= 0 {
      this.m_lockerBack[i] = true;
    } else if IsDefined(object) && TandemWorldOverlay.Overlay() {
      let records = object.tandemBackRecord;
      let seeds = object.tandemBackSeed;
      let counts = object.tandemBackCount;
      let k = 0;
      let size = Min(ArraySize(records), Min(ArraySize(seeds), ArraySize(counts)));
      while k < size {
        this.CountOut(locker.hash, records[k], seeds[k], counts[k]);
        k += 1;
      }
      if size > 0 {
        TandemNative.Log(s"v record: \(size) item(s) back from security locker \(TandemNative.EntityHex(locker)), filled before the session: counted out of our V's record (our save's locker keeps them)");
      }
    }
    if IsDefined(object) {
      ArrayClear(object.tandemBackRecord);
      ArrayClear(object.tandemBackSeed);
      ArrayClear(object.tandemBackCount);
    }
  }

  // Counted out of the V now from here on (Lockers).
  private func CountOut(locker: Uint64, record: TweakDBID, seed: Uint32, count: Int32) -> Void {
    if count <= 0 {
      return;
    }
    let i = 0;
    let size = ArraySize(this.m_outRecord);
    while i < size {
      if this.m_outRecord[i] == record && this.m_outSeed[i] == seed && this.m_outLocker[i] == locker {
        this.m_outCount[i] += count;
        return;
      }
      i += 1;
    }
    ArrayPush(this.m_outLocker, locker);
    ArrayPush(this.m_outRecord, record);
    ArrayPush(this.m_outSeed, seed);
    ArrayPush(this.m_outCount, count);
  }

  // How many of `quantity` (one item of the V now) the snapshot counts out,
  // taken from what it has still to count out.
  private func TakeOut(record: TweakDBID, seed: Uint32, quantity: Int32) -> Int32 {
    let i = 0;
    let size = Min(ArraySize(this.m_outRecord), ArraySize(this.m_outLeft));
    while i < size {
      if this.m_outRecord[i] == record && this.m_outSeed[i] == seed {
        let taken = Max(0, Min(quantity, this.m_outLeft[i]));
        this.m_outLeft[i] -= taken;
        return taken;
      }
      i += 1;
    }
    return 0;
  }

  // What each locker holds now, those in our world (their items handed in
  // after the event: its DisarmComponent unequips first). One asked back
  // and empty is done with.
  private func ReadLockers() -> Void {
    let transactions = GameInstance.GetTransactionSystem(this.m_game);
    let i = 0;
    while i < ArraySize(this.m_lockers) {
      let locker = this.m_lockers[i];
      let object = GameInstance.FindEntityByID(this.m_game, locker) as GameObject;
      let done = false;
      if IsDefined(object) {
        this.ForgetHeld(locker);
        let items: array<wref<gameItemData>>;
        transactions.GetItemList(object, items);
        let count = 0;
        for item in items {
          if IsDefined(item) && item.GetQuantity() > 0 {
            ArrayPush(this.m_heldIn, locker);
            ArrayPush(this.m_held, item);
            ArrayPush(this.m_heldRecord, ItemID.GetTDBID(item.GetID()));
            ArrayPush(this.m_heldSeed, ItemID.GetRngSeed(item.GetID()));
            ArrayPush(this.m_heldCount, item.GetQuantity());
            count += 1;
          }
        }
        done = count == 0 && this.m_lockerBack[i];
      }
      if done {
        TandemNative.Log(s"v record: our weapons are back from security locker \(TandemNative.EntityHex(locker))");
        ArrayErase(this.m_lockers, i);
        ArrayErase(this.m_lockerBack, i);
      } else {
        i += 1;
      }
    }
  }

  private func ForgetHeld(locker: EntityID) -> Void {
    let i = ArraySize(this.m_heldIn) - 1;
    while i >= 0 {
      if this.m_heldIn[i] == locker {
        ArrayErase(this.m_heldIn, i);
        ArrayErase(this.m_held, i);
        ArrayErase(this.m_heldRecord, i);
        ArrayErase(this.m_heldSeed, i);
        ArrayErase(this.m_heldCount, i);
      }
      i -= 1;
    }
  }

  private func ForgetLockers() -> Void {
    this.m_stored = TandemStored.New(this.m_game);
    ArrayClear(this.m_lockers);
    ArrayClear(this.m_lockerBack);
    ArrayClear(this.m_heldIn);
    ArrayClear(this.m_held);
    ArrayClear(this.m_heldRecord);
    ArrayClear(this.m_heldSeed);
    ArrayClear(this.m_heldCount);
    ArrayClear(this.m_outLocker);
    ArrayClear(this.m_outRecord);
    ArrayClear(this.m_outSeed);
    ArrayClear(this.m_outCount);
    ArrayClear(this.m_outLeft);
  }

  // The record's V, the game's own way: the ledger as the session left
  // it, then everything else round by round (FixRound: vrecord::Restore
  // decides each round's steps, the XP first). No save of the game while
  // the rounds run; the save waits a second after the last (Tick).
  private func Give(now: Float) -> Void {
    let player = GetPlayer(this.m_game);
    this.m_gave = false;
    if !IsDefined(player) {
      // Not given: the record waits for the next load of this V.
      TandemDegraded.Fallback("v record failed", "no V to give the gains to");
      this.m_given = true;
      this.m_givenAt = now;
      return;
    }
    this.m_gave = true;
    this.m_before = TandemEvening.Read(player);
    this.m_newItems = 0;
    this.GiveLock();
    // The ledger: what we did in co-op, as the session left it. Each half
    // of a word is read as a Uint64: StringToInt is an Int32, and a half of
    // 2^31 or more (a journal hash, a reward record, one in two) read as 0,
    // the noted own content and its reward lost on the way home
    // (own-hustle-home, 2026-12-06 23:05).
    let words: array<Uint64>;
    let i = 0;
    let count = TandemWorldOverlay.RecordLedgerCount();
    while i < count {
      let parts = StrSplit(TandemWorldOverlay.RecordLedgerLine(i), " ");
      if ArraySize(parts) == 2 {
        let high = StringToUint64(parts[0]) % 4294967296ul;
        let low = StringToUint64(parts[1]) % 4294967296ul;
        ArrayPush(words, high * 4294967296ul + low);
      }
      i += 1;
    }
    let story = this.m_story;
    if count > 0 && IsDefined(story) {
      story.LedgerFromRecord(words);
    }
    if IsDefined(story) {
      story.LockersFromRecord();
    }
    TandemNative.Log(s"home: our V's gains given back: \(count) ledger words now; its XP, development and items round by round");
    this.m_fixRound = 1;
    this.m_fixAt = now + 0.5;
  }

  private func Save() -> Void {
    this.m_saved = 0;
    this.m_asked = true;
    if !TandemWorldOverlay.SavesOn() {
      TandemNative.Log("home: a test game (saves = off): no save, counted as written");
      this.m_saved = 1;
      this.m_savedAny = true;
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
    if success {
      this.m_savedAny = true;
    }
    return false;
  }
}

// The crafting specs our V knows, hidden ones too (a spec is learnt once:
// what the craft book keeps, persistent, read for the record).
@addMethod(CraftBook)
public final func TandemKnownRecipes() -> array<TweakDBID> {
  let recipes: array<TweakDBID>;
  for recipe in this.m_knownRecipes {
    ArrayPush(recipes, recipe.targetItem);
  }
  return recipes;
}

// Every equipment area our V's loadout holds, its slots as they are.
@addMethod(EquipmentSystemPlayerData)
public final func TandemEquipAreas() -> array<SEquipArea> {
  return this.m_equipment.equipAreas;
}

// What a security locker held as our V asked for it back (its Arm event,
// queued to our V, gives all of it: DisarmComponent.ArmOwner), read for the
// record's tick (TandemVRecord.LockerUsed: a locker filled before the
// session). Written by its own wrap alone.
@addField(SecurityLocker)
public let tandemBackRecord: array<TweakDBID>;

@addField(SecurityLocker)
public let tandemBackSeed: array<Uint32>;

@addField(SecurityLocker)
public let tandemBackCount: array<Int32>;

// Our V hands its weapons to a security locker, or takes them back: told
// to the record's tick (TandemVRecord.LockerUsed). Only our V uses one here.
// A take-back first notes what the locker holds (its Arm is queued: the
// items are still in it here).
// job thread safe: reads the event, its executor and the locker's own
// inventory, writes only this locker's own fields, enqueues (a device's
// event)
@wrapMethod(SecurityLocker)
protected cb func OnUseSecurityLocker(evt: ref<UseSecurityLocker>) -> Bool {
  let handIn = IsDefined(evt.prop) && !FromVariant<Bool>(evt.prop.first);
  let executor = evt.GetExecutor();
  let player = GetPlayer(this.GetGame());
  let ours = TandemNative.IsStarted() && IsDefined(executor) && IsDefined(player) && executor.GetEntityID() == player.GetEntityID();
  if ours && !handIn {
    let items: array<wref<gameItemData>>;
    GameInstance.GetTransactionSystem(this.GetGame()).GetItemList(this, items);
    let records: array<TweakDBID>;
    let seeds: array<Uint32>;
    let counts: array<Int32>;
    for item in items {
      if IsDefined(item) && item.GetQuantity() > 0 {
        let id = item.GetID();
        ArrayPush(records, ItemID.GetTDBID(id));
        ArrayPush(seeds, ItemID.GetRngSeed(id));
        ArrayPush(counts, item.GetQuantity());
        TandemLoot.Back(item);
      }
    }
    this.tandemBackRecord = records;
    this.tandemBackSeed = seeds;
    this.tandemBackCount = counts;
  }
  let result = wrappedMethod(evt);
  if ours {
    TandemStreaming.QueueStreamed(TandemStreamKind.SecurityLocker(), this.GetEntityID(), n"None", handIn);
  }
  return result;
}
