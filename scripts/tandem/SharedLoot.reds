// One loot for every player (docs/architecture/loot.md, "Shared loot"): what
// a container, a body or a thing lying in the world holds is one list, and
// who takes something first has it. Here: the things near our V, what our
// world's copy of each holds (said to TandemShelf), what it is to hold (done),
// and the races our V lost (given back). Whose the list is, what is a take, a
// claim or a repair: core's (tandem/loot.hpp, loot::Shelf).
//
// Never in a list, as they were: quest items and keycards (each game's copy
// keeps its own, TandemLoot gives them to every player).
//
// tools/game.sh cmd loot near | loot goto | loot empty | loot put RECORD
// | loot body | loot body empty

// A thing that holds loot, in our world.
public class TandemLootPlace {
  public let kind: Int32;
  public let id: Uint64;
  // Its entities here: one, or the several things an NPC let fall.
  public let entities: array<EntityID>;
  public let at: Vector4;
  // A body's (or what fell from one): the NPC's session id (0: one the
  // ledger laid) and its body here.
  public let isBody: Bool;
  public let isDrop: Bool;
  public let npc: Uint32;
  public let body: EntityID;
  // A loose item of the world: not swapped for the list's.
  public let loose: Bool;
  // A container the game spawned as it ran: it is in no other world.
  public let alone: Bool;
  public let told: Bool;
  public let bornAt: Float;
  // Not looked at before (its loot is being rolled, or taken off it).
  public let readyAt: Float;
  // Last looked at with something there (a loose thing vanishes as taken).
  public let seenAt: Float;
  // Its body left a bag in its place: looked for until then.
  public let bagUntil: Float;
  // Seen emptied at once by something: its bag is looked for a tick.
  public let bare: Bool;
}

// An NPC that fell: what its hands held (TandemFellNews.Of, from the hook).
public class TandemFellNews extends IScriptable {
  public let id: EntityID;
  public let held: array<ItemID>;

  public static func Of(npc: ref<NPCPuppet>) -> ref<TandemFellNews> {
    let news = new TandemFellNews();
    news.id = npc.GetEntityID();
    let transactions = GameInstance.GetTransactionSystem(npc.GetGame());
    for slot in [t"AttachmentSlots.WeaponRight", t"AttachmentSlots.WeaponLeft"] {
      let item = transactions.GetItemInSlot(npc, slot);
      if IsDefined(item) {
        ArrayPush(news.held, item.GetItemID());
      }
    }
    return news;
  }
}

public class TandemFell {
  public let news: ref<TandemFellNews>;
  public let at: Float;
  public let place: ref<TandemLootPlace>;
  // What lies on the ground beside it is its own (loot::FellFrom).
  public let drops: ref<TandemLootPlace>;
}

public class TandemSharedLoot {
  private let m_game: GameInstance;
  private let m_loot: wref<TandemLoot>;
  private let m_places: array<ref<TandemLootPlace>>;
  private let m_fallen: array<ref<TandemFell>>;
  // Host: what guests asked about that our world has, until it is said.
  private let m_asked: array<EntityID>;
  private let m_askedAt: array<Float>;
  // Bodies shown empty a moment after they fall (TandemLoot.Emptied).
  private let m_emptied: array<EntityID>;
  private let m_emptiedAt: array<Float>;
  private let m_you: Uint32;
  private let m_host: Bool;
  // The thing whose window is open, said again once as its list was here.
  private let m_open: EntityID;
  // Alone: when the things gone from our world were last forgotten.
  private let m_trimmedAt: Float;
  private let m_backs: Int32;

  public func Start(game: GameInstance, loot: wref<TandemLoot>) -> Void {
    this.m_game = game;
    this.m_loot = loot;
    this.m_you = 0u;
    ArrayClear(this.m_fallen);
    ArrayClear(this.m_asked);
    ArrayClear(this.m_askedAt);
    ArrayClear(this.m_emptied);
    ArrayClear(this.m_emptiedAt);
    if TandemNative.You() == 0u {
      TandemShelf.End();
    }
  }

  // The stats that make a rolled item what it is, each before what the game
  // derives from it (kMaxLootStats of them at most).
  public static func Stats() -> array<gamedataStatType> {
    return [gamedataStatType.NPCWeaponDropRandomizer, gamedataStatType.LootLevel, gamedataStatType.RandomCurveInput, gamedataStatType.MaxQualityWhenLooted, gamedataStatType.RollForPlusOnMaxQuality, gamedataStatType.RollForPlusBelowMaxQuality, gamedataStatType.ForceQualityHelper, gamedataStatType.Quality, gamedataStatType.IsItemPlus, gamedataStatType.PowerLevel, gamedataStatType.ItemLevel];
  }

  // A quest's item or a keycard: in no list.
  public static func Quests(data: wref<gameItemData>) -> Bool {
    return data.HasTag(n"Quest") || Equals(RPGManager.GetItemType(data.GetID()), gamedataItemType.Gen_Keycard);
  }

  // ---- what comes ----

  // A body of `id` is emptied a moment from now.
  public func Empties(id: EntityID, now: Float) -> Void {
    ArrayPush(this.m_emptied, id);
    ArrayPush(this.m_emptiedAt, now);
    let place = this.PlaceOf(id);
    if IsDefined(place) {
      place.readyAt = now + 1.5;
    }
  }

  private func PlaceOf(entity: EntityID) -> ref<TandemLootPlace> {
    for place in this.m_places {
      if ArrayContains(place.entities, entity) {
        return place;
      }
    }
    return null;
  }

  private func Find(kind: Int32, id: Uint64) -> ref<TandemLootPlace> {
    for place in this.m_places {
      if place.kind == kind && place.id == id {
        return place;
      }
    }
    return null;
  }

  // A thing's place, the one it had before (a body laid again, a container
  // back) or a new one.
  private func PlaceAt(kind: Int32, id: Uint64, entity: EntityID, now: Float) -> ref<TandemLootPlace> {
    let place = this.Find(kind, id);
    if !IsDefined(place) {
      place = new TandemLootPlace();
      place.kind = kind;
      place.id = id;
      ArrayPush(this.m_places, place);
    }
    ArrayClear(place.entities);
    if EntityID.IsDefined(entity) {
      ArrayPush(place.entities, entity);
      let object = GameInstance.FindEntityByID(this.m_game, entity) as GameObject;
      if IsDefined(object) {
        place.at = object.GetWorldPosition();
      }
    }
    place.bornAt = now;
    return place;
  }

  // Containers and loose items come in with the world, in a session or not.
  private func Arrived(now: Float) -> Void {
    for came in TandemStreaming.TakeStreamed(TandemStreamKind.LootPlace()) {
      let object = GameInstance.FindEntityByID(this.m_game, came.entity) as GameObject;
      if IsDefined(object) {
        let place = this.PlaceAt(TandemLootKind.Placed(), EntityID.ToHash(came.entity), came.entity, now);
        place.loose = IsDefined(object as gameItemDropObject);
        place.alone = !EntityID.IsStatic(came.entity);
        place.readyAt = now;
      }
    }
  }

  // NPCs that fell: one the session shares has one loot, a body the ledger
  // laid too, and a corpse placed in the world as it is, like a container.
  // Another (the street's, each game's own) is ours alone.
  public func Fell(now: Float) -> Void {
    let system = GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"TandemSystem") as TandemSystem;
    let npcs = IsDefined(system) ? system.NpcsSync() : null;
    for queued in TandemStreaming.TakeObjects(TandemObjectKind.Fell()) {
      let news = queued.object as TandemFellNews;
      if IsDefined(news) && IsDefined(npcs) && this.m_you != 0u {
        this.FellOne(news, npcs, now);
      }
    }
    let i = ArraySize(this.m_fallen) - 1;
    while i >= 0 {
      if now - this.m_fallen[i].at > 4.0 {
        ArrayErase(this.m_fallen, i);
      }
      i -= 1;
    }
  }

  private func FellOne(news: ref<TandemFellNews>, npcs: ref<TandemNpcs>, now: Float) -> Void {
    let npc = npcs.NpcOf(news.id);
    let placed = npc != 0u ? TandemRegions.PlacedOf(npc) : npcs.LaidFor(news.id);
    if npc != 0u || EntityID.IsDefined(placed) {
      this.FellAs(news, npc, placed, now);
    } else if EntityID.IsStatic(news.id) {
      let place = this.PlaceAt(TandemLootKind.Placed(), EntityID.ToHash(news.id), news.id, now);
      place.readyAt = now + 1.1;
    }
  }

  private func FellAs(news: ref<TandemFellNews>, npc: Uint32, placed: EntityID, now: Float) -> Void {
    let named = EntityID.IsDefined(placed);
    let id = named ? EntityID.ToHash(placed) : Cast<Uint64>(npc);
    let fell = new TandemFell();
    fell.news = news;
    fell.at = now;
    let place = this.PlaceAt(named ? TandemLootKind.Placed() : TandemLootKind.Npc(), id, news.id, now);
    place.isBody = true;
    place.npc = npc;
    place.body = news.id;
    // Its loot is rolled by its fall; a proxy's is checked a second on
    // (TandemLoot.CheckCorpse), and nobody may loot it for two.
    let emptied = ArrayFindFirst(this.m_emptied, news.id);
    place.readyAt = now + (emptied >= 0 ? 1.5 : 1.1);
    if emptied >= 0 {
      ArrayErase(this.m_emptied, emptied);
      ArrayErase(this.m_emptiedAt, emptied);
    }
    fell.place = place;
    if npc != 0u {
      let none = EntityID.FromHash(0ul);
      let drops = this.PlaceAt(named ? TandemLootKind.DropOfPlaced() : TandemLootKind.DropOfNpc(), id, none, now);
      drops.isBody = true;
      drops.isDrop = true;
      drops.npc = npc;
      drops.body = news.id;
      drops.at = place.at;
      drops.readyAt = now + 1.1;
      fell.drops = drops;
    }
    ArrayPush(this.m_fallen, fell);
  }

  // A thing on the ground that just appeared: what an NPC that fell there
  // held, or its ammunition. True: it is that NPC's.
  // script logic: gathers what the engine says of both; whose it is, is
  // core's (loot::FellFrom).
  public func Dropped(drop: ref<gameItemDropObject>, now: Float) -> Bool {
    let items: array<wref<gameItemData>>;
    GameInstance.GetTransactionSystem(this.m_game).GetItemList(drop, items);
    let best: ref<TandemFell>;
    let bestFit = 1000.0;
    for fell in this.m_fallen {
      if IsDefined(fell.drops) {
        for data in items {
          let id = data.GetID();
          let held = false;
          for gun in fell.news.held {
            held = held || ItemID.GetTDBID(gun) == ItemID.GetTDBID(id) && ItemID.GetRngSeed(gun) == ItemID.GetRngSeed(id);
          }
          let fit = TandemShelf.FellFrom(held, Equals(RPGManager.GetItemType(id), gamedataItemType.Con_Ammo), Vector4.Distance(drop.GetWorldPosition(), fell.place.at), now - fell.at);
          if fit >= 0.0 && fit < bestFit {
            best = fell;
            bestFit = fit;
          }
        }
      }
    }
    if !IsDefined(best) {
      return false;
    }
    if !ArrayContains(best.drops.entities, drop.GetEntityID()) {
      ArrayPush(best.drops.entities, drop.GetEntityID());
      best.drops.at = drop.GetWorldPosition();
      TandemNative.LogDebug(s"loot: \(ArraySize(items)) item(s) fell from npc \(best.drops.npc)");
    }
    return true;
  }

  // A body of ours goes and left a bag where it lay: its loot is there now.
  public func Bagged(body: EntityID, at: Vector4, now: Float) -> Void {
    let place = this.PlaceOf(body);
    if IsDefined(place) {
      ArrayClear(place.entities);
      place.at = at;
      place.bagUntil = now + 5.0;
    }
  }

  // The bag: a loot object that appeared there.
  public func FindBag(bag: ref<GameObject>, now: Float) -> Bool {
    if !IsDefined(bag) {
      return false;
    }
    for place in this.m_places {
      if now < place.bagUntil && Vector4.Distance(bag.GetWorldPosition(), place.at) < 3.0 {
        place.bagUntil = 0.0;
        place.bare = false;
        ArrayClear(place.entities);
        ArrayPush(place.entities, bag.GetEntityID());
        TandemNative.LogDebug(s"loot: thing \(place.kind):\(EntityID.ToDebugString(EntityID.FromHash(place.id))) lies in a bag now");
        return true;
      }
    }
    return false;
  }

  // ---- the tick ----

  public func Tick(you: Uint32, host: Bool, now: Float) -> Void {
    this.Arrived(now);
    this.Session(you, host);
    let player = GetPlayer(this.m_game);
    if you == 0u {
      this.Trim(now);
      return;
    }
    if !IsDefined(player) {
      return;
    }
    if host {
      this.Questions(now);
      if TandemShelf.FarChanged() {
        this.m_loot.KeepFar(TandemShelf.Far());
      }
    }
    this.Around(player, now);
    this.GiveBack(player);
    this.Window();
  }

  // A session begins, ends, or goes on in a new world.
  private func Session(you: Uint32, host: Bool) -> Void {
    if you == this.m_you {
      return;
    }
    if you == 0u {
      TandemShelf.End();
    } else if TandemShelf.Begin(you, host) && host {
      TandemShelf.SetFar(this.m_loot.FarKept());
    }
    this.m_you = you;
    this.m_host = host;
  }

  private func Around(player: ref<GameObject>, now: Float) -> Void {
    let here = player.GetWorldPosition();
    let i = ArraySize(this.m_places) - 1;
    while i >= 0 {
      let place = this.m_places[i];
      let metres = Vector4.Distance(here, place.at);
      if metres < 45.0 {
        this.Visit(place, here, now);
      } else if metres > 150.0 && !IsDefined(this.First(place)) {
        // Streamed out (one comes back as new: the shelf remembers it).
        ArrayErase(this.m_places, i);
      }
      i -= 1;
    }
  }

  // Alone nothing looks at them: those that left with the streets driven
  // through are forgotten every 10 s (an evening alone kept every container of
  // the city, each new one sought among all).
  private func Trim(now: Float) -> Void {
    if now - this.m_trimmedAt < 10.0 && now >= this.m_trimmedAt {
      return;
    }
    this.m_trimmedAt = now;
    let kept: array<ref<TandemLootPlace>>;
    for place in this.m_places {
      if IsDefined(this.First(place)) {
        ArrayPush(kept, place);
      }
    }
    this.m_places = kept;
  }

  private func First(place: ref<TandemLootPlace>) -> ref<GameObject> {
    for id in place.entities {
      let object = GameInstance.FindEntityByID(this.m_game, id) as GameObject;
      if IsDefined(object) {
        return object;
      }
    }
    return null;
  }

  private func Ready(place: ref<TandemLootPlace>, object: ref<GameObject>, now: Float) -> Bool {
    if now < place.readyAt {
      return false;
    }
    let container = object as gameLootContainerBase;
    return !IsDefined(container) || container.TandemLootReady() || now - place.bornAt > 3.0;
  }

  // script logic: where the thing is and whether it is there; what the look
  // means is the shelf's.
  private func Visit(place: ref<TandemLootPlace>, here: Vector4, now: Float) -> Void {
    let object = this.First(place);
    if IsDefined(object) {
      place.at = object.GetWorldPosition();
    }
    let look = TandemShelf.LookAt(place.kind, place.id, Vector4.Distance(here, place.at));
    if look == 0 || !this.Ready(place, object, now) {
      return;
    }
    if place.alone {
      this.Alone(place, object, look == 2);
      return;
    }
    // Gone as our V stood by it: a loose thing, a drop, taken whole.
    let gone = !IsDefined(object);
    if gone && !place.isDrop && !(place.loose && look == 2 && now - place.seenAt < 0.6) {
      return;
    }
    this.Look(place, look == 2, now);
    if !gone {
      place.seenAt = now;
    }
  }

  // One the game spawned as it ran (an airdrop): in no other world, told once
  // as our V comes to it.
  private func Alone(place: ref<TandemLootPlace>, object: ref<GameObject>, inReach: Bool) -> Void {
    if inReach && !place.told && IsDefined(object) && !RPGManager.IsInventoryEmpty(object) {
      place.told = true;
      TandemDegraded.Fallback("loot not shared", s"\(NameToString(object.GetClassName())) \(EntityID.ToDebugString(object.GetEntityID())): spawned by our game alone, no other player has it");
    }
  }

  private func Look(place: ref<TandemLootPlace>, inReach: Bool, now: Float) -> Void {
    let held = this.Say(place, inReach);
    // A body emptied at once: by our V, or into a bag (dropped in a
    // container, disposed of) that appears next.
    if held == 0 && place.isBody && !place.isDrop && !place.bare && TandemShelf.Left(place.kind, place.id) > 0 {
      place.bare = true;
      place.bagUntil = now + 0.5;
      return;
    }
    place.bare = held == 0;
    let count = TandemShelf.See();
    if count > 0 {
      let i = 0;
      while i < count {
        this.Do(place, i, TandemShelf.WantAt(i));
        i += 1;
      }
      this.Say(place, inReach);
      TandemShelf.Settled();
      this.Changed(place);
      TandemNative.LogDebug(s"loot: thing \(place.kind):\(EntityID.ToDebugString(EntityID.FromHash(place.id))): \(count) change(s) to our copy, \(TandemShelf.Left(place.kind, place.id)) stack(s) in it");
    }
    if !place.told && TandemShelf.StateOf(place.kind, place.id) == 3 {
      place.told = true;
      TandemDegraded.Fallback("loot not shared", s"thing \(place.kind):\(EntityID.ToDebugString(EntityID.FromHash(place.id))): no list of it came: what our own game rolled");
    }
  }

  // What our copy holds, to the shelf; how many stacks.
  private func Say(place: ref<TandemLootPlace>, inReach: Bool) -> Int32 {
    TandemShelf.Look(place.kind, place.id, this.Ours(place), place.isBody, place.loose || place.isDrop, inReach);
    let stats = TandemSharedLoot.Stats();
    let count = 0;
    for id in place.entities {
      let object = GameInstance.FindEntityByID(this.m_game, id) as GameObject;
      let items: array<wref<gameItemData>>;
      if IsDefined(object) {
        GameInstance.GetTransactionSystem(this.m_game).GetItemList(object, items);
      }
      for data in items {
        if IsDefined(data) && !TandemSharedLoot.Quests(data) {
          count += 1;
          let stack = TandemLoot.StackOf(data.GetID(), data.GetQuantity());
          if TandemShelf.Item(stack.record, stack.seed, stack.quantity, RPGManager.IsItemIconic(data)) {
            for stat in stats {
              if data.HasStatData(stat) {
                TandemShelf.Stat(EnumInt(stat), data.GetStatValueByType(stat));
              }
            }
          }
        }
      }
    }
    return count;
  }

  // Whose word its list is: an NPC's owner's, the host's for the rest.
  private func Ours(place: ref<TandemLootPlace>) -> Bool {
    if !place.isBody {
      return this.m_host;
    }
    let system = GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"TandemSystem") as TandemSystem;
    let npcs = IsDefined(system) ? system.NpcsSync() : null;
    return IsDefined(npcs) && npcs.Owns(place.npc);
  }

  private func Do(place: ref<TandemLootPlace>, index: Int32, want: TandemShelfWant) -> Void {
    if want.how == 0 {
      this.Give(place, index, want);
      return;
    }
    let stack = new TandemWorldStack();
    stack.record = want.record;
    stack.seed = want.seed;
    let left = want.quantity;
    for id in place.entities {
      let object = GameInstance.FindEntityByID(this.m_game, id) as GameObject;
      if want.how == 1 {
        left -= left > 0 ? this.m_loot.RemoveFrom(object, stack, left) : 0;
      } else {
        this.Stamp(this.m_loot.DataOf(object, stack), index, want.stats);
      }
    }
  }

  // Into our copy, each unique item under an id of its own; what an NPC let
  // fall, from its body to the ground.
  private func Give(place: ref<TandemLootPlace>, index: Int32, want: TandemShelfWant) -> Void {
    let target = place.isDrop ? GameInstance.FindEntityByID(this.m_game, place.body) as GameObject : this.First(place);
    if !IsDefined(target) || !TDBID.IsValid(want.record) {
      return;
    }
    let transactions = GameInstance.GetTransactionSystem(this.m_game);
    let given = 0;
    while given < want.quantity {
      let many = want.seed != 0u ? 1 : want.quantity;
      let id = want.seed != 0u ? ItemID.CreateFromSeedWithOffset(want.record, want.seed, 0) : ItemID.FromTDBID(want.record);
      transactions.GiveItem(target, id, many);
      this.Stamp(transactions.GetItemData(target, id), index, want.stats);
      if place.isDrop {
        this.LetFall(place, target, id, many);
      }
      given += many;
    }
  }

  private func LetFall(place: ref<TandemLootPlace>, body: ref<GameObject>, id: ItemID, quantity: Int32) -> Void {
    for fell in this.m_fallen {
      if fell.drops == place {
        // (Known by its own id as it appears: Dropped.)
        ArrayPush(fell.news.held, id);
        fell.at = TandemSharedLoot.Now(this.m_game);
      }
    }
    let at = body.GetWorldPosition();
    at.Z += 0.3;
    let manager = GameInstance.GetLootManager(this.m_game);
    let fell = false;
    if quantity == 1 {
      fell = manager.SpawnItemDrop(body, id, at);
    } else {
      let drop: array<DropInstruction>;
      ArrayPush(drop, DropInstruction.Create(id, quantity));
      fell = manager.SpawnItemDropOfManyItems(body, drop, n"None", at);
    }
    TandemNative.LogDebug(s"loot: what npc \(place.npc) let fall, on the ground here too: \(TandemNames.Of(ItemID.GetTDBID(id))) (\(fell))");
  }

  public static func Now(game: GameInstance) -> Float {
    return EngineTime.ToFloat(GameInstance.GetSimTime(game));
  }

  // The list's stats on our copy's item, as VRecord sets one (SetStat): a
  // saved modifier of the difference, by as much as one moves it.
  private func Stamp(data: wref<gameItemData>, index: Int32, stats: Int32) -> Void {
    if !IsDefined(data) {
      return;
    }
    let known = TandemSharedLoot.Stats();
    let system = GameInstance.GetStatsSystem(this.m_game);
    let id = data.GetStatsObjectID();
    let s = 0;
    while s < stats {
      let stat = IntEnum<gamedataStatType>(TandemShelf.WantStat(index, s));
      if ArrayContains(known, stat) {
        let before = data.GetStatValueByType(stat);
        let delta = ClampF(TandemShelf.WantValue(index, s), -1000.0, 1000.0) - before;
        if AbsF(delta) > 0.0001 {
          let probe = RPGManager.CreateStatModifier(stat, gameStatModifierType.Additive, delta);
          system.AddModifier(id, probe);
          let moved = data.GetStatValueByType(stat) - before;
          system.RemoveModifier(id, probe);
          if moved / delta > 0.05 {
            system.AddSavedModifier(id, RPGManager.CreateStatModifier(stat, gameStatModifierType.Additive, delta * delta / moved));
          }
        }
      }
      s += 1;
    }
  }

  // What the thing shows (its glow, its prompt) from what it holds now.
  private func Changed(place: ref<TandemLootPlace>) -> Void {
    for id in place.entities {
      let object = GameInstance.FindEntityByID(this.m_game, id) as GameObject;
      let container = object as gameLootContainerBase;
      let drop = object as gameItemDropObject;
      if IsDefined(container) {
        container.TandemLootChanged();
      } else if IsDefined(drop) {
        drop.TandemLootChanged();
      } else if IsDefined(object as gameLootBag) {
        (object as gameLootBag).TandemLootChanged();
      } else if IsDefined(object as ScriptedPuppet) {
        ScriptedPuppet.EvaluateLootQualityByTask(object as ScriptedPuppet);
      }
    }
  }

  // Races our V lost: what it took goes out of its pack again.
  private func GiveBack(player: ref<GameObject>) -> Void {
    for back in TandemShelf.TakeBacks() {
      let stack = new TandemWorldStack();
      stack.record = back.record;
      stack.seed = back.seed;
      let removed = this.m_loot.RemoveFrom(player, stack, back.quantity);
      this.m_backs += removed;
      let name = this.m_loot.NameOf(back.winner);
      TandemNative.Log(s"loot: \(TandemNames.Of(back.record)) x\(back.quantity) went to \(back.winner == 0u ? "nobody (it was gone)" : name) first: \(removed) given back");
      TandemText.NoticeAs(this.m_game, SimpleMessageType.Neutral, 4.0, back.winner == 0u ? "Loot-Taken" : "Loot-TakenBy", name);
    }
  }

  // ---- host: what guests ask about ----

  // A placed thing our world has: what it holds, wherever our V is. None:
  // the list is the asker's (Absent).
  private func Questions(now: Float) -> Void {
    for entity in TandemShelf.TakeQuestions() {
      ArrayPush(this.m_asked, entity);
      ArrayPush(this.m_askedAt, now);
    }
    let i = ArraySize(this.m_asked) - 1;
    while i >= 0 {
      let entity = this.m_asked[i];
      let place = this.Find(TandemLootKind.Placed(), EntityID.ToHash(entity));
      let object = IsDefined(place) && !place.isBody ? this.First(place) : null;
      if !IsDefined(object) {
        TandemShelf.Absent(entity);
      } else if this.Ready(place, object, now) {
        this.Look(place, false, now);
      }
      if !IsDefined(object) || this.Ready(place, object, now) || now - this.m_askedAt[i] > 4.0 {
        ArrayErase(this.m_asked, i);
        ArrayErase(this.m_askedAt, i);
      }
      i -= 1;
    }
  }

  // ---- the loot window ----

  // One kept shut (LootingGameController below) opens once its list is here:
  // said again once as it may show, whether or not a tick saw it shut (shut and
  // free again between two, it stayed shut until V looked away). The game draws
  // nothing anew for the same window said twice (IsUpdateRequired).
  private func Window() -> Void {
    let interactions = GameInstance.GetBlackboardSystem(this.m_game).Get(GetAllBlackboardDefs().UIInteractions);
    if !IsDefined(interactions) {
      return;
    }
    let value = interactions.GetVariant(GetAllBlackboardDefs().UIInteractions.LootData);
    let none = EntityID.FromHash(0ul);
    if !IsDefined(value) {
      this.m_open = none;
      return;
    }
    let data = FromVariant<LootData>(value);
    let id = EntityID.ToHash(data.ownerId);
    if !data.isActive || TandemShelf.Hides(TandemLootKind.Placed(), id) {
      this.m_open = none;
    } else if this.m_open != data.ownerId {
      this.m_open = data.ownerId;
      if TandemShelf.StateOf(TandemLootKind.Placed(), id) != 0 {
        interactions.SetVariant(GetAllBlackboardDefs().UIInteractions.LootData, value, true);
      }
    }
  }

  // ---- (test) tools/game.sh cmd loot near | goto | empty | put RECORD |
  // body | body empty ----

  // The nearest container, or body, with something in it, its list here or not.
  private func Nearest(player: ref<GameObject>, reach: Float, bodies: Bool, orEmpty: Bool) -> ref<TandemLootPlace> {
    let best: ref<TandemLootPlace>;
    let bestAt = reach;
    for place in this.m_places {
      let object = this.First(place);
      let wanted = bodies ? place.isBody && !place.isDrop : IsDefined(object as gameLootContainerBase) && !place.alone;
      if wanted && IsDefined(object) && (orEmpty || !RPGManager.IsInventoryEmpty(object)) {
        let metres = Vector4.Distance(object.GetWorldPosition(), player.GetWorldPosition());
        if metres < bestAt {
          best = place;
          bestAt = metres;
        }
      }
    }
    return best;
  }

  private func Report(place: ref<TandemLootPlace>, player: ref<GameObject>) -> Void {
    let object = this.First(place);
    let items: array<wref<gameItemData>>;
    GameInstance.GetTransactionSystem(this.m_game).GetItemList(object, items);
    let at = object.GetWorldPosition();
    TandemNative.Log(s"loot near: thing \(place.kind):\(place.id), \(NameToString(object.GetClassName())) \(TandemNative.EntityHex(object.GetEntityID())) at \(at.X) \(at.Y) \(at.Z), \(Vector4.Distance(at, player.GetWorldPosition())) m, state \(TandemShelf.StateOf(place.kind, place.id)), \(ArraySize(items)) item(s)");
    for data in items {
      if IsDefined(data) {
        let stack = TandemLoot.StackOf(data.GetID(), data.GetQuantity());
        TandemNative.Log(s"loot near:   \(TandemNames.Of(stack.record)) x\(stack.quantity) seed \(stack.seed) quality \(data.GetStatValueByType(gamedataStatType.Quality))\(TandemSharedLoot.Quests(data) ? " (quest)" : "")");
      }
    }
  }

  public func Run(command: String, player: ref<GameObject>) -> Void {
    let bodies = StrBeginsWith(command, "loot body");
    let place = this.Nearest(player, bodies || Equals(command, "loot goto") ? 200.0 : 6.0, bodies, StrBeginsWith(command, "loot put "));
    if !IsDefined(place) {
      TandemNative.Log(s"\(command): nothing with something in it (\(ArraySize(this.m_places)) things known)");
      return;
    }
    let object = this.First(place);
    if Equals(command, "loot goto") {
      // Before it, where it is reached from.
      let to = object.GetWorldPosition() + object.GetWorldForward() * 1.2;
      GameInstance.GetTeleportationFacility(this.m_game).Teleport(player, to, Vector4.ToRotation(object.GetWorldPosition() - to));
      this.Report(place, player);
    } else if Equals(command, "loot empty") || Equals(command, "loot body empty") {
      // As "take all".
      let ok = GameInstance.GetTransactionSystem(this.m_game).TransferAllItems(object, player);
      TandemNative.Log(s"\(command): \(TandemNative.EntityHex(object.GetEntityID())): \(ok)");
    } else if StrBeginsWith(command, "loot put ") {
      let record = TDBID.Create(StrAfterFirst(command, "put "));
      let ok = GameInstance.GetTransactionSystem(this.m_game).GiveItem(object, ItemID.FromTDBID(record), 1);
      TandemNative.Log(s"loot put: \(TandemNames.Of(record)) in \(TandemNative.EntityHex(object.GetEntityID())): \(ok)");
    } else {
      this.Report(place, player);
    }
  }
}

// ---- the game's own ----

// What its death or knock-out leaves (its loot is rolled there, its gun falls).
// job thread safe: reads the hands, and enqueues what it read (TandemObjectKind.Fell).
@wrapMethod(NPCPuppet)
protected func OnIncapacitated() -> Void {
  if TandemNative.You() == 0u {
    wrappedMethod();
    return;
  }
  let news = TandemFellNews.Of(this);
  wrappedMethod();
  TandemStreaming.QueueObject(TandemObjectKind.Fell(), news, 0.0, 0.0);
}

// Containers and loose items coming in with the world: queued only.
@wrapMethod(gameLootContainerBase)
protected cb func OnGameAttached() -> Bool {
  let result = wrappedMethod();
  TandemStreaming.QueueStreamed(TandemStreamKind.LootPlace(), this.GetEntityID(), n"None", true);
  return result;
}

@wrapMethod(gameItemDropObject)
protected final cb func OnGameAttached() -> Bool {
  let result = wrappedMethod();
  if EntityID.IsStatic(this.GetEntityID()) {
    TandemStreaming.QueueStreamed(TandemStreamKind.LootPlace(), this.GetEntityID(), n"None", true);
  }
  return result;
}

// Its loot is in it (the game fills it as it comes in).
@addMethod(gameLootContainerBase)
public final func TandemLootReady() -> Bool {
  return this.wasLootInitalized || this.IsLogicReady();
}

@addMethod(gameLootContainerBase)
public final func TandemLootChanged() -> Void {
  this.EvaluateLootQualityByTask();
  if !this.IsEmpty() {
    this.RegisterToHUDManagerByTask(true);
  }
  this.RequestHUDRefresh();
}

@addMethod(gameItemDropObject)
public final func TandemLootChanged() -> Void {
  this.EvaluateLootQualityByTask();
  this.RequestHUDRefresh();
}

@addMethod(gameLootBag)
public final func TandemLootChanged() -> Void {
  this.EvaluateLootQualityByTask();
  this.RequestHUDRefresh();
}

// A container's window stays shut while its list is on its way (3 s at most):
// what it shows never changes under the player's eyes but by a take.
// job thread safe: reads the value and asks the shelf (its own lock).
@wrapMethod(LootingGameController)
protected cb func OnUpdateData(value: Variant) -> Bool {
  let data = FromVariant<LootData>(value);
  if data.isActive && TandemShelf.Hides(TandemLootKind.Placed(), EntityID.ToHash(data.ownerId)) {
    data.isActive = false;
    return wrappedMethod(ToVariant(data));
  }
  return wrappedMethod(value);
}
