// Loot in co-op (docs/architecture/loot.md, "Loot").
//
// What containers, bodies and the things lying in the world hold is one list
// for every player: SharedLoot.reds. Here, for bodies:
// - a guest's proxy is killed by the host's word (Npcs.reds, Die) and dies
//   the game's way: NPCPuppet.OnIncapacitated runs ProcessLoot, which rolls
//   its corpse's loot; we check that it did (rolling it if the death did
//   not), and its owner's list takes that roll's place;
// - a proxy corpse the host's body takes away (Npcs.reds, Remove) leaves
//   what it still holds as a loot bag, as vanilla does for a disposed body.
//
// What a V drops from its inventory on purpose is a shared world item, the
// host's: it lies in every game and the first to pick a stack up keeps it.
// So is what a vending machine drops for a V that bought it: the buyer's
// game drops it as vanilla does, every other game has its own copy of the
// machine drop it (the game's own drop and its sound, not a bag).
// The dropper's game spawns its bag as vanilla does and sends it; the host
// numbers it and every other game spawns a copy (the same records and
// seeds) where it lies. Picking a stack up is immediate (no wait on the
// network) and a claim to the host; the rare loser of a race (both picked
// it up within a ping) gives it back, with a notice.
//
// Quest and important items are every player's, so no quest breaks: an item
// tagged Quest (quest items, their keys and shards), a keycard, or an
// iconic item (not bought at a vendor) that comes into a V's inventory
// goes into every other V's too, by the game's own item-add path (its
// pickup notification), unless that V has one already (SharedItem). The
// host's own quests see it in the host's inventory whoever looted it. The
// important items on a host NPC's corpse are put on the guests' proxy
// corpses too, so a guest finds them where the host would; a second copy
// of an item co-op already gave is taken back out on arrival. Quest
// rewards are Story.reds' (QuestReward: GiveReward, items, money, XP).
//
// tools/game.sh cmd loot | loot drop RECORD [N] | loot take | loot corpse
// | loot share RECORD | loot vend | loot near | loot goto | loot empty
// | loot put RECORD | loot body | loot body empty (SharedLoot.reds)

public class TandemWorldStack {
  public let record: TweakDBID;
  public let seed: Uint32;
  public let quantity: Int32;
  // Gone from our copy (picked up, here or elsewhere).
  public let taken: Bool;
  // Our V picked it up: claimed (sent), granted (the host said so).
  public let ours: Bool;
  public let claimed: Bool;
  // How many of it our V had at the last look (to see it arrive).
  public let had: Int32;
  // A copy: how many of it its holder had before it was given (what is
  // left there beyond it, the drop did not take; -1: not given).
  public let holderHad: Int32;
}

public class TandemWorldItem {
  // The host's number (0: ours, not numbered yet), and our token for ours.
  public let id: Uint32;
  public let token: Uint32;
  public let dropper: Uint32;
  // Ours: dropped from our inventory (or bought at a machine), so its bag
  // is the one vanilla spawned.
  public let ownDrop: Bool;
  // The vending machine that dropped it (none: a V's bag).
  public let machine: EntityID;
  public let position: Vector4;
  public let stacks: array<ref<TandemWorldStack>>;
  // Its bag in our world, once found.
  public let entity: EntityID;
  // A copy we spawned (another player's drop), from whose inventory, when.
  public let spawned: Bool;
  public let holder: EntityID;
  public let spawnedAt: Float;
  public let warned: Bool;
  // Why its copy waits, as last logged (0: not waiting; 1 too far, 2 no holder).
  public let waiting: Int32;
  public let seenAt: Float;
}

// A loot object that just appeared in our world, to tell which bag is which.
public class TandemLootSeen {
  public let id: EntityID;
  public let at: Float;
  // PuppetGuns has said what it is.
  public let told: Bool;
}

public class TandemLootTick extends DelayCallback {
  public let loot: wref<TandemLoot>;
  // Its chain: Begin starts one, the world's detach ends it (should a tick
  // still pending find the next world begun).
  public let chain: Int32;

  public func Call() -> Void {
    if IsDefined(this.loot) {
      this.loot.Tick(this.chain);
    }
  }
}

// A proxy's corpse, a moment after its death rolled its loot.
public class TandemCorpseCheck extends DelayCallback {
  public let game: GameInstance;
  public let id: EntityID;
  // A body shown again after our load (TandemLoot.Emptied).
  public let emptied: Bool;

  public func Call() -> Void {
    TandemLoot.CheckCorpse(this.game, this.id);
    if this.emptied {
      TandemLoot.Empty(this.game, this.id);
    }
  }
}

// A host NPC's corpse, a moment after its death rolled its loot.
public class TandemHostCorpseCheck extends DelayCallback {
  public let game: GameInstance;
  public let id: EntityID;
  public let npc: Uint32;

  public func Call() -> Void {
    TandemLoot.CheckHostCorpse(this.game, this.id, this.npc);
  }
}

// A proxy corpse that left its loot bag: deleted once the bag is out.
public class TandemDeleteLater extends DelayCallback {
  public let id: EntityID;

  public func Call() -> Void {
    TandemEntities.Delete(this.id);
  }
}

// An item of our V's own on its way back to it, from the stash, a trunk or a
// weapons check (TandemLoot.Back): queued before it moves, so it is taken
// before its arrival.
public class TandemItemBack extends IScriptable {
  public let id: ItemID;
}

public class TandemLoot extends ScriptableSystem {
  private let m_inGame: Bool;
  // The current tick chain (TandemLootTick.chain).
  private let m_chain: Int32;
  private let m_you: Uint32;
  // We host the session (read while in one: EndSession comes after it).
  private let m_host: Bool;
  private let m_items: array<ref<TandemWorldItem>>;
  private let m_seen: array<ref<TandemLootSeen>>;
  // Guest: bags of a session that ended whose bodies were out of our world
  // then (EndSession could not empty them): emptied when they come back
  // (Leftovers). Kept, they were in our world and the host's both (no trip
  // home: host_world off, a join's save that failed; pass 6).
  private let m_leftover: array<ref<TandemWorldItem>>;
  // Important items co-op gave our V, and those still on their way in.
  private let m_given: array<TweakDBID>;
  private let m_giving: array<TweakDBID>;
  // The unique ones our V has had this game run, by their own ids: one of
  // them coming in again is our V's, back (TakeAdded). Its pack is read once
  // a session.
  private let m_had: array<ItemID>;
  private let m_hadRead: Bool;
  // One loot for every player (SharedLoot.reds), and (host) in our save the
  // lists of what guests took from out of our world (loot::Shelf::Far).
  private let m_shared: ref<TandemSharedLoot>;
  private persistent let m_far: array<Uint64>;

  public func FarKept() -> array<Uint64> {
    return this.m_far;
  }

  public func KeepFar(far_: array<Uint64>) -> Void {
    this.m_far = far_;
  }

  public static func Get(game: GameInstance) -> ref<TandemLoot> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemLoot") as TandemLoot;
  }

  private final func OnPlayerAttach(request: ref<PlayerAttachRequest>) -> Void {
    if GameInstance.GetSystemRequestsHandler().IsPreGame() {
      return;
    }
    this.Begin();
  }

  // At the load, or when the co-op menu starts a session in a loaded game
  // (TandemSystem.BeginSession): once per game, after a session was chosen.
  public func Begin() -> Void {
    // Solo too while the recorder is on (recorder_full records our drops and
    // important items: RecordAdded, DropShared, Dispensed).
    if this.m_inGame || !TandemNative.IsConfigured() && !TandemNative.RecorderOn() {
      return;
    }
    this.m_inGame = true;
    this.m_chain += 1;
    this.m_you = 0u;
    ArrayClear(this.m_items);
    ArrayClear(this.m_seen);
    ArrayClear(this.m_leftover);
    this.m_hadRead = false;
    TandemStreaming.TakeStreamed(TandemStreamKind.Loot());
    TandemStreaming.TakeObjects(TandemObjectKind.Fell());
    if !IsDefined(this.m_shared) {
      this.m_shared = new TandemSharedLoot();
    }
    this.m_shared.Start(this.GetGameInstance(), this);
    // Bags (gameLootBag) and single item drops (gameItemDropObject).
    let callbacks = GameInstance.GetCallbackSystem();
    callbacks.RegisterCallback(n"Entity/Attach", this, n"OnLootAttach").AddTarget(EntityTarget.Type(n"gameLootBag"));
    callbacks.RegisterCallback(n"Entity/Attach", this, n"OnLootAttach").AddTarget(EntityTarget.Type(n"gameLootObject"));
    this.Schedule();
  }

  private final func OnPlayerDetach(request: ref<PlayerDetachRequest>) -> Void {
    if TandemSystem.LentBodyWent(this.GetGameInstance(), request) {
      return;
    }
    this.m_inGame = false;
    this.m_chain += 1;
    ArrayClear(this.m_items);
    ArrayClear(this.m_seen);
    ArrayClear(this.m_leftover);
  }

  // Bags and item drops appearing (any: only those near a world item matter).
  // Attaches may run on job threads while the world streams in: queued only,
  // taken by Seen on the tick.
  private cb func OnLootAttach(event: ref<EntityLifecycleEvent>) {
    let entity = event.GetEntity();
    if !this.m_inGame || this.m_you == 0u || !IsDefined(entity) {
      return;
    }
    TandemStreaming.QueueStreamed(TandemStreamKind.Loot(), entity.GetEntityID(), n"None", true);
  }

  private func Seen() -> Void {
    let streamed = TandemStreaming.TakeStreamed(TandemStreamKind.Loot());
    if this.m_you == 0u && ArraySize(this.m_leftover) == 0 {
      return;
    }
    for event in streamed {
      if ArraySize(this.m_seen) >= 64 {
        return;
      }
      let known = false;
      for other in this.m_seen {
        if other.id == event.entity {
          known = true;
        }
      }
      if !known {
        let seen = new TandemLootSeen();
        seen.id = event.entity;
        seen.at = this.Now();
        ArrayPush(this.m_seen, seen);
      }
    }
  }

  // A gun a partner's puppet let fall is a copy: nobody takes it (looked at
  // for 2 s after it came, its item may be put in after it). Known by the
  // item itself: a gun of the same record is somebody's own.
  // So is what an NPC let fall: its gun, its ammunition, one for every player.
  private func PuppetGuns() -> Void {
    let system = GameInstance.GetScriptableSystemsContainer(this.GetGameInstance()).Get(n"TandemSystem") as TandemSystem;
    if !IsDefined(system) {
      return;
    }
    system.NoteGiven();
    for seen in this.m_seen {
      let drop = GameInstance.FindEntityByID(this.GetGameInstance(), seen.id) as gameItemDropObject;
      if IsDefined(drop) && !seen.told && this.Now() - seen.at < 2.0 {
        seen.told = this.m_shared.Dropped(drop, this.Now()) || this.EmptyPuppetGun(system, drop);
      }
      if !seen.told && this.m_shared.FindBag(GameInstance.FindEntityByID(this.GetGameInstance(), seen.id) as GameObject, this.Now()) {
        seen.told = true;
      }
    }
  }

  // Told: a copy (emptied), or a gun of a record a puppet was given, not that
  // one (left, its seed in the log beside theirs).
  private func EmptyPuppetGun(system: ref<TandemSystem>, drop: ref<gameItemDropObject>) -> Bool {
    let transactions = GameInstance.GetTransactionSystem(this.GetGameInstance());
    let items: array<wref<gameItemData>>;
    transactions.GetItemList(drop, items);
    for data in items {
      let id = data.GetID();
      let record = ItemID.GetTDBID(id);
      let player = system.GivenTo(id);
      if player != 0u {
        transactions.RemoveAllItems(drop);
        TandemNative.Log(s"loot: \(TandemNames.Of(record)) that player \(player)'s puppet let fall is a copy: emptied (seed \(ItemID.GetRngSeed(id)))");
        return true;
      }
      let seeds = system.GivenSeeds(record);
      if StrLen(seeds) > 0 {
        TandemNative.Log(s"loot: \(TandemNames.Of(record)) on the ground (seed \(ItemID.GetRngSeed(id))) is no puppet's copy (given:\(seeds)): left");
        return true;
      }
    }
    return false;
  }

  // A tick of the current chain, in a game.
  private func Ticking(chain: Int32) -> Bool {
    return this.m_inGame && chain == this.m_chain;
  }

  private func Schedule() -> Void {
    let tick = new TandemLootTick();
    tick.loot = this;
    tick.chain = this.m_chain;
    GameInstance.GetDelaySystem(this.GetGameInstance()).DelayCallback(tick, 0.25, false);
  }

  private func Now() -> Float {
    return EngineTime.ToFloat(GameInstance.GetSimTime(this.GetGameInstance()));
  }

  public func Tick(chain: Int32) -> Void {
    if !this.Ticking(chain) {
      return;
    }
    // The next tick first: nothing below can end the chain.
    this.Schedule();
    let you = TandemNative.You();
    if you != this.m_you {
      if this.m_you != 0u {
        this.EndSession();
      }
      this.m_you = you;
    }
    if you != 0u {
      this.m_host = TandemNative.IsHost();
    }
    this.Seen();
    this.m_shared.Fell(this.Now());
    this.PuppetGuns();
    this.Leftovers();
    this.TakeAdded(you);
    let events = TandemNative.TakeLootEvents();
    if you != 0u {
      for event in events {
        if event.kind == 1 {
          this.Appeared(event);
        } else if event.kind == 2 {
          this.Taken(event);
        } else if event.kind == 3 {
          this.SharedLooted(event);
        } else if event.kind == 4 {
          this.SharedOnCorpse(event);
        }
      }
      this.Bind();
      this.Watch();
      this.SpawnCopies();
    }
    this.m_shared.Tick(you, this.m_host, this.Now());
  }

  // ---- what our V drops ----

  // Our V dropped these from its inventory (the backpack or inventory menu
  // closing with items to drop, Loot.reds' wraps below). In a session we
  // drop them as vanilla's RPGManager.DropManyItems does, in one bag, and
  // share it; false: not in a session, vanilla drops them.
  public static func DropShared(player: wref<PlayerPuppet>, queue: array<ItemModParams>) -> Bool {
    if !IsDefined(player) || ArraySize(queue) == 0 {
      return false;
    }
    if TandemNative.You() == 0u {
      TandemLoot.RecordDrop(player, queue);
      return false;
    }
    let loot = TandemLoot.Get(player.GetGame());
    return IsDefined(loot) && loot.Drop(player, queue);
  }

  private func Drop(player: ref<GameObject>, queue: array<ItemModParams>) -> Bool {
    let game = this.GetGameInstance();
    let instructions: array<DropInstruction>;
    let item = new TandemWorldItem();
    let records: array<TweakDBID>;
    let seeds: array<Uint32>;
    let quantities: array<Int32>;
    // One bag shares 16 stacks (proto::WorldItem): more at once are dropped
    // the usual way, all of them, rather than the rest kept in the
    // inventory with nothing dropped.
    let stacks = TandemLoot.Stacks(queue);
    if stacks > 16 {
      TandemNative.Log(s"loot: we dropped \(stacks) stacks at once (a bag shares 16): dropped the usual way, not shared");
      TandemDegraded.Fallback("loot not shared", s"\(stacks) stacks dropped at once (a bag shares 16): dropped the usual way");
      return false;
    }
    for entry in queue {
      if entry.quantity > 0 {
        ArrayPush(instructions, DropInstruction.Create(entry.itemID, entry.quantity));
        RPGManager.ReturnRetrievableWeaponMods(RPGManager.GetItemData(game, player, entry.itemID), player);
        let stack = TandemLoot.StackOf(entry.itemID, entry.quantity);
        ArrayPush(item.stacks, stack);
        ArrayPush(records, stack.record);
        ArrayPush(seeds, stack.seed);
        ArrayPush(quantities, stack.quantity);
      }
    }
    if ArraySize(instructions) == 0 {
      return false;
    }
    let at = player.GetWorldPosition();
    if !GameInstance.GetLootManager(game).SpawnItemDropOfManyItems(player, instructions, n"playerDropBag", at) {
      TandemNative.Log("loot: the game would not drop our items: dropped the usual way, not shared");
      TandemDegraded.Fallback("loot not shared", "the game would not drop our items as a bag: dropped the usual way");
      return false;
    }
    // (New for this game run: a bag of a world before a load keeps its own.)
    item.token = TandemNative.NextDropToken();
    item.dropper = this.m_you;
    item.ownDrop = true;
    item.position = at;
    ArrayPush(this.m_items, item);
    TandemNative.SendWorldItem(item.token, at, records, seeds, quantities, EntityID.FromHash(0ul));
    TandemNative.Log(s"loot: we dropped \(ArraySize(item.stacks)) stack(s) (\(TandemNames.Of(records[0])) x\(quantities[0])...): shared, token \(item.token)");
    return true;
  }

  // ---- the recorder, solo (recorder_full: RecordSolo.reds) ----

  // What our V drops, as a session's drop says it (a token of this run, no
  // number: no host); vanilla drops it as solo does.
  private static func RecordDrop(player: wref<PlayerPuppet>, queue: array<ItemModParams>) -> Void {
    if !TandemRecord.Loot() {
      return;
    }
    let records: array<TweakDBID>;
    let seeds: array<Uint32>;
    let quantities: array<Int32>;
    for entry in queue {
      if entry.quantity > 0 && ArraySize(records) < 16 {
        let stack = TandemLoot.StackOf(entry.itemID, entry.quantity);
        ArrayPush(records, stack.record);
        ArrayPush(seeds, stack.seed);
        ArrayPush(quantities, stack.quantity);
      }
    }
    if ArraySize(records) == 0 {
      return;
    }
    let token = TandemNative.NextDropToken();
    TandemNative.SendWorldItem(token, player.GetWorldPosition(), records, seeds, quantities, EntityID.FromHash(0ul));
    TandemNative.Log(s"loot: we dropped \(ArraySize(records)) stack(s) (\(TandemNames.Of(records[0])) x\(quantities[0])...): recorded, token \(token)");
  }

  // What a machine dropped for our V, as a session's says it.
  private static func RecordMachine(machine: ref<VendingMachine>, id: ItemID, quantity: Int32, at: Vector4) -> Void {
    let stack = TandemLoot.StackOf(id, quantity);
    let records = [stack.record];
    let seeds = [stack.seed];
    let quantities = [quantity];
    let token = TandemNative.NextDropToken();
    TandemNative.SendWorldItem(token, at, records, seeds, quantities, machine.GetEntityID());
    TandemNative.Log(s"loot: machine \(TandemNative.EntityHex(machine.GetEntityID())) dropped our \(TandemNames.Of(stack.record)): recorded, token \(token)");
  }

  // The important items come into our V's inventory since the last tick
  // (Added), each one our V still holds as a session's word of it.
  private func RecordAdded(added: array<TandemQueuedObject>) -> Void {
    let player = GetPlayer(this.GetGameInstance());
    if ArraySize(added) == 0 || !IsDefined(player) || !TandemRecord.Loot() {
      return;
    }
    let ts = GameInstance.GetTransactionSystem(this.GetGameInstance());
    for queued in added {
      let data = queued.object as gameItemData;
      if IsDefined(data) && ts.HasItem(player, data.GetID()) {
        let stack = TandemLoot.StackOf(data.GetID(), Cast<Int32>(queued.a));
        TandemNative.SendSharedItem(0, 0u, stack.record, stack.seed, stack.quantity);
        TandemNative.Log(s"loot: we got \(TandemNames.Of(stack.record)) x\(stack.quantity): recorded");
      }
    }
  }

  // ---- what a vending machine drops for our V ----

  // Our V's money (the test command's line).
  public static func Money(game: GameInstance) -> Int32 {
    let player = GetPlayer(game);
    if !IsDefined(player) {
      return 0;
    }
    return GameInstance.GetTransactionSystem(game).GetItemQuantity(player, MarketSystem.Money());
  }

  // What a machine dropped: the item its stock has less of after the
  // dispense than before (Vendor.DispenseItemFromVendor drops exactly when
  // RemoveItemsFromStock took one: final-2.51.reds 106173); none: nothing
  // fell (sold out, the item not in its stock).
  public static func Fell(before: array<SItemStack>, after: array<SItemStack>) -> ItemID {
    for was in before {
      if TandemLoot.Stocked(after, was.itemID) < TandemLoot.Stocked(before, was.itemID) {
        return was.itemID;
      }
    }
    return ItemID.None();
  }

  public static func Stocked(stock: array<SItemStack>, id: ItemID) -> Int32 {
    let count = 0;
    for stack in stock {
      if stack.itemID == id {
        count += stack.quantity;
      }
    }
    return count;
  }

  // A machine of our game dropped `id` (bought by our V, or free: its
  // hack, an ice machine, a quest): a shared world item, numbered by the
  // host; our own can is the one the machine dropped (found by Bind as our
  // drop's bag is).
  public static func Dispensed(machine: ref<VendingMachine>, id: ItemID, quantity: Int32, at: Vector4) -> Void {
    if !IsDefined(machine) || !ItemID.IsValid(id) || quantity <= 0 {
      return;
    }
    if TandemNative.You() == 0u {
      if TandemRecord.Loot() {
        TandemLoot.RecordMachine(machine, id, quantity, at);
      }
      return;
    }
    let loot = TandemLoot.Get(machine.GetGame());
    if IsDefined(loot) {
      loot.Share(machine, id, quantity, at);
    }
  }

  private func Share(machine: ref<VendingMachine>, id: ItemID, quantity: Int32, at: Vector4) -> Void {
    let item = new TandemWorldItem();
    let stack = TandemLoot.StackOf(id, quantity);
    ArrayPush(item.stacks, stack);
    let records: array<TweakDBID>;
    let seeds: array<Uint32>;
    let quantities: array<Int32>;
    ArrayPush(records, stack.record);
    ArrayPush(seeds, stack.seed);
    ArrayPush(quantities, quantity);
    // (New for this game run: a bag of a world before a load keeps its own.)
    item.token = TandemNative.NextDropToken();
    item.dropper = this.m_you;
    item.ownDrop = true;
    item.position = at;
    item.machine = machine.GetEntityID();
    ArrayPush(this.m_items, item);
    TandemNative.SendWorldItem(item.token, at, records, seeds, quantities, item.machine);
    TandemNative.Log(s"loot: machine \(TandemNative.EntityHex(item.machine)) dropped our \(TandemNames.Of(stack.record)): shared, token \(item.token)");
  }

  // Another V's purchase, dropped by our own copy of its machine: the
  // machine's own drop (the item passes through its inventory, as vanilla's
  // does) and its sound. False: no copy of the machine here.
  private func DropFromMachine(item: ref<TandemWorldItem>) -> Bool {
    let machine = GameInstance.FindEntityByID(this.GetGameInstance(), item.machine) as VendingMachine;
    if !IsDefined(machine) {
      return false;
    }
    for stack in item.stacks {
      if !stack.taken {
        machine.TandemDropCopy(TandemLoot.ItemOf(stack), stack.quantity, item.position);
      }
    }
    return true;
  }

  // The stacks a drop queue holds (the entries of a quantity).
  private static func Stacks(queue: array<ItemModParams>) -> Int32 {
    let count = 0;
    for entry in queue {
      if entry.quantity > 0 {
        count += 1;
      }
    }
    return count;
  }

  // ---- the host's word ----

  // One stack of a world item (the host's numbering): ours coming back
  // numbered, or another player's to spawn a copy of.
  private func Appeared(event: TandemLootEvent) -> Void {
    let item = this.Find(event.id);
    if !IsDefined(item) && event.player == this.m_you {
      item = this.FindToken(event.token);
      if IsDefined(item) && event.stack == 0 {
        item.id = event.id;
        ArrayClear(item.stacks);
        TandemNative.Log(s"loot: our drop (token \(event.token)) is world item \(event.id)");
      }
    }
    if !IsDefined(item) {
      if event.stack != 0 {
        return; // its first stack was missed: never half a bag
      }
      item = new TandemWorldItem();
      item.id = event.id;
      item.dropper = event.player;
      item.position = Vector4(event.x, event.y, event.z, 1.0);
      item.machine = event.machine;
      ArrayPush(this.m_items, item);
      TandemNative.Log(s"loot: world item \(event.id) from player \(event.player) lies at (\(event.x), \(event.y), \(event.z)): \(event.stacks) stack(s)");
    }
    if event.stack < ArraySize(item.stacks) {
      // A bag we have, as the host has it now (sent again with a refused
      // claim): a stack gone there is gone here too.
      let known = item.stacks[event.stack];
      if event.quantity <= 0 && !known.taken && !known.ours {
        known.taken = true;
        let removed = this.RemoveFrom(this.ObjectOf(item), known, known.quantity);
        let back = this.TakenFromUs(item, known, removed, 0u);
        TandemNative.Log(s"loot: world item \(item.id) stack \(event.stack) was already taken on the host: \(removed) removed from our copy, \(back) from our V");
        this.Forget(item);
      }
      return;
    }
    if event.stack != ArraySize(item.stacks) {
      return; // out of order: not expected on a reliable channel
    }
    let stack = new TandemWorldStack();
    stack.record = event.record;
    stack.seed = event.seed;
    stack.quantity = event.quantity;
    // An item our game lacks (a mod; the plugin said so on screen): never
    // in our copy, so it stays in the host's bag for a player who has it.
    stack.taken = event.quantity <= 0 || !TDBID.IsValid(event.record);
    ArrayPush(item.stacks, stack);
    if item.ownDrop {
      // The bag is the one vanilla gave us: what it holds now is what we
      // dropped; anything already gone was taken by someone else.
      stack.had = this.CountIn(GetPlayer(this.GetGameInstance()), stack);
    }
  }

  // Who has a stack now: us (our claim granted), or someone else (taken
  // from our copy; if our V picked it up too, it goes back).
  private func Taken(event: TandemLootEvent) -> Void {
    let item = this.Find(event.id);
    if !IsDefined(item) || event.stack < 0 || event.stack >= ArraySize(item.stacks) {
      return;
    }
    let stack = item.stacks[event.stack];
    let what = s"\(TandemNames.Of(stack.record)) x\(stack.quantity)";
    if event.player == this.m_you {
      stack.ours = true;
      stack.taken = true;
      TandemNative.Log(s"loot: world item \(item.id) stack \(event.stack) (\(what)) is ours");
    } else if stack.ours {
      // Someone was first: what our V picked up goes back to nobody (the
      // winner has it in their game).
      let player = GetPlayer(this.GetGameInstance());
      let back = this.RemoveFrom(player, stack, stack.quantity);
      stack.ours = false;
      stack.taken = true;
      let name = this.NameOf(event.player);
      TandemNative.Log(s"loot: world item \(item.id) stack \(event.stack) (\(what)) went to \(event.player == 0u ? "nobody (it was gone)" : name) first: \(back) given back");
      TandemText.NoticeAs(this.GetGameInstance(), SimpleMessageType.Neutral, 4.0, event.player == 0u ? "Loot-Taken" : "Loot-TakenBy", name);
      // Nobody: the host has no such bag any more (every stack taken, the
      // news of it lost). The rest of our copy goes too: no ghost bag.
      if event.player == 0u {
        let object = this.ObjectOf(item);
        for other in item.stacks {
          if !other.taken && !other.ours {
            other.taken = true;
            this.RemoveFrom(object, other, other.quantity);
          }
        }
        TandemNative.Log(s"loot: world item \(item.id) is gone on the host: our copy emptied");
      }
    } else {
      stack.taken = true;
      let removed = this.RemoveFrom(this.ObjectOf(item), stack, stack.quantity);
      let back = this.TakenFromUs(item, stack, removed, event.player);
      TandemNative.Log(s"loot: \(this.NameOf(event.player)) took world item \(item.id) stack \(event.stack) (\(what)): \(removed) removed from our copy, \(back) from our V");
    }
    this.Forget(item);
  }

  // Another player has a stack our copy no longer held all of: our V picked
  // it up since the last Watch (0.25 s), before its claim was sent. What it
  // got of it since then goes back to nobody, as a race lost (the winner
  // has it in their game); left with our V, the stack was in two games
  // (pass 6). Only for a bag of our world Watch reads (bound: `had` is what
  // our V held at its last read). Answers how many.
  private func TakenFromUs(item: ref<TandemWorldItem>, stack: ref<TandemWorldStack>, removed: Int32, winner: Uint32) -> Int32 {
    if removed >= stack.quantity || !EntityID.IsDefined(item.entity) || !IsDefined(this.ObjectOf(item)) {
      return 0;
    }
    let player = GetPlayer(this.GetGameInstance());
    if !IsDefined(player) {
      return 0;
    }
    let extra = Min(this.CountIn(player, stack) - stack.had, stack.quantity - removed);
    if extra <= 0 {
      return 0;
    }
    let back = this.RemoveFrom(player, stack, extra);
    let name = this.NameOf(winner);
    TandemText.NoticeAs(this.GetGameInstance(), SimpleMessageType.Neutral, 4.0, winner == 0u ? "Loot-Taken" : "Loot-TakenBy", name);
    return back;
  }

  // ---- our world's copy of each item ----

  // Which bag is which: an item without one takes a loot object that
  // appeared within 3 m of where it lies holding its first stack.
  private func Bind() -> Void {
    let now = this.Now();
    let kept: array<ref<TandemLootSeen>>;
    for seen in this.m_seen {
      if now - seen.at < 15.0 {
        ArrayPush(kept, seen);
      }
    }
    this.m_seen = kept;
    for item in this.m_items {
      if !EntityID.IsDefined(item.entity) {
        let first = this.FirstLeft(item);
        if IsDefined(first) {
          let best = -1;
          let bestDistance = 3.0;
          let i = 0;
          while i < ArraySize(this.m_seen) {
            let object = GameInstance.FindEntityByID(this.GetGameInstance(), this.m_seen[i].id) as GameObject;
            if IsDefined(object) {
              let distance = Vector4.Distance(object.GetWorldPosition(), item.position);
              if distance < bestDistance && this.CountIn(object, first) > 0 {
                best = i;
                bestDistance = distance;
              }
            }
            i += 1;
          }
          if best >= 0 {
            this.BindTo(item, this.m_seen[best].id);
            ArrayErase(this.m_seen, best);
          }
        }
      }
    }
  }

  private func BindTo(item: ref<TandemWorldItem>, id: EntityID) -> Void {
    item.entity = id;
    let object = this.ObjectOf(item);
    let player = GetPlayer(this.GetGameInstance());
    // Stacks taken while we had not found it yet.
    for stack in item.stacks {
      if stack.taken && !stack.ours {
        this.RemoveFrom(object, stack, stack.quantity);
      }
      stack.had = this.CountIn(player, stack);
    }
    // A copy: what the game left in its holder's inventory, if anything (the
    // drop moves the given items into the bag, as a V's own drop: only what
    // the holder has beyond what it had before is ours to take back, never
    // its own; our V's MaxDocs went with a partner's dropped ones).
    if item.spawned {
      let holder = GameInstance.FindEntityByID(this.GetGameInstance(), item.holder) as GameObject;
      if IsDefined(holder) {
        for stack in item.stacks {
          if stack.holderHad >= 0 {
            let extra = Min(this.CountIn(holder, stack) - stack.holderHad, stack.quantity);
            if extra > 0 {
              this.RemoveFrom(holder, stack, extra);
            }
          }
        }
      }
    }
    TandemNative.Log(s"loot: world item \(item.id)\(item.ownDrop ? " (ours)" : "") found in our world");
  }

  // Our V picking stacks up: gone from our copy of the bag (only our V
  // loots in our world; the others' takes are marked taken before they are
  // taken out). Whether it shows up in V's inventory is not asked: an item
  // the game turns into something else on pickup (a consumable, a crafting
  // part) never would (loot-drop, 2026-11-18: taken, never seen arriving).
  private func Watch() -> Void {
    let player = GetPlayer(this.GetGameInstance());
    if !IsDefined(player) {
      return;
    }
    for item in this.m_items {
      if EntityID.IsDefined(item.entity) {
        let object = this.ObjectOf(item);
        let near = Vector4.Distance(player.GetWorldPosition(), item.position) < 5.0;
        let i = 0;
        for stack in item.stacks {
          if !stack.taken && !stack.ours {
            let mine = this.CountIn(player, stack);
            let left = IsDefined(object) ? this.CountIn(object, stack) : -1;
            // Gone from the bag, or the bag gone with our V standing by it.
            if left == 0 || (left < 0 && near) {
              stack.ours = true;
              TandemNative.Log(s"loot: we picked up world item \(item.id) stack \(i) (\(TandemNames.Of(stack.record)) x\(stack.quantity); bag \(left < 0 ? "gone" : "empty"), ours \(stack.had) -> \(mine))");
            }
            stack.had = mine;
          }
          if stack.ours && !stack.claimed && item.id != 0u {
            stack.claimed = true;
            TandemNative.TakeWorldItem(item.id, i);
          }
          i += 1;
        }
        // Streamed out with nothing picked up: found again when it returns.
        if !IsDefined(object) && !near {
          let none = EntityID.FromHash(0ul);
          item.entity = none;
        }
      }
    }
  }

  // Another player's drop near our V: a copy of its bag where it lies, from
  // the dropper's puppet (an inventory the items can leave from).
  private func SpawnCopies() -> Void {
    let game = this.GetGameInstance();
    let player = GetPlayer(game);
    if !IsDefined(player) {
      return;
    }
    let now = this.Now();
    for item in this.m_items {
      if item.spawned && !EntityID.IsDefined(item.entity) && !item.warned && now - item.spawnedAt > 10.0 {
        item.warned = true;
        TandemNative.Log(s"loot: world item \(item.id): our copy never showed up");
      }
      if item.seenAt <= 0.0 {
        item.seenAt = now;
      }
      let far = Vector4.Distance(player.GetWorldPosition(), item.position);
      if !item.ownDrop && !item.spawned && IsDefined(this.FirstLeft(item)) && far >= 80.0 {
        this.Waiting(item, 1, s"\(far) m away");
      }
      // A machine's sale: our copy of the machine drops it; with none here
      // 5 s on and our V within 30 m, the usual bag (a lesser path).
      if EntityID.IsDefined(item.machine) && !item.ownDrop && !item.spawned && IsDefined(this.FirstLeft(item)) && far < 80.0 {
        if this.DropFromMachine(item) {
          item.spawned = true;
          item.spawnedAt = now;
          TandemNative.Log(s"loot: world item \(item.id) from player \(item.dropper): dropped by our machine \(TandemNative.EntityHex(item.machine))");
        } else if far < 30.0 && now - item.seenAt >= 5.0 {
          TandemDegraded.Fallback("vending can", s"world item \(item.id): no machine \(TandemNative.EntityHex(item.machine)) here: a bag where it fell");
          item.machine = EntityID.FromHash(0ul);
        } else {
          this.Waiting(item, 3, "its machine is not in our world yet");
        }
      }
      if !EntityID.IsDefined(item.machine) && !item.ownDrop && !item.spawned && IsDefined(this.FirstLeft(item)) && far < 80.0 {
        // The dropper's puppet; any remote player's; after 2 s our own V
        // (the item passes through its inventory, as our own drop would).
        let holder = this.HolderFor(item.dropper);
        if !IsDefined(holder) && now - item.seenAt >= 2.0 {
          holder = player;
        }
        if !IsDefined(holder) {
          this.Waiting(item, 2, "no puppet to drop it from yet");
        }
        if IsDefined(holder) {
          let viaUs = holder.GetEntityID() == player.GetEntityID();
          let ts = GameInstance.GetTransactionSystem(game);
          let instructions: array<DropInstruction>;
          for stack in item.stacks {
            stack.holderHad = -1;
            if !stack.taken {
              let id = TandemLoot.ItemOf(stack);
              if viaUs {
                ArrayPush(this.m_giving, stack.record);
              }
              stack.holderHad = this.CountIn(holder, stack);
              ts.GiveItem(holder, id, stack.quantity);
              ArrayPush(instructions, DropInstruction.Create(id, stack.quantity));
            }
          }
          let ok = GameInstance.GetLootManager(game).SpawnItemDropOfManyItems(holder, instructions, n"playerDropBag", item.position);
          if !ok {
            // No bag: what we gave its holder to drop comes back out (our
            // V kept it for nothing until pass 5), and no copy is bound.
            // Its gift stays on its way (m_giving): the item's arrival,
            // queued, takes it (OurImportant); taken out here first, that
            // arrival went out as our own loot, an important item shared.
            for stack in item.stacks {
              if !stack.taken {
                // Only what it was given (never its own: as BindTo).
                let extra = Min(this.CountIn(holder, stack) - stack.holderHad, stack.quantity);
                if extra > 0 {
                  this.RemoveFrom(holder, stack, extra);
                }
              }
            }
            TandemDegraded.Fallback("loot not shared", s"world item \(item.id): the game would not drop our copy of its bag");
          }
          item.spawned = true;
          item.spawnedAt = now;
          item.holder = holder.GetEntityID();
          TandemNative.Log(s"loot: world item \(item.id) from player \(item.dropper): copy spawning (\(ok))\(viaUs ? ", through our V" : "")");
        }
      }
    }
  }

  // Why a copy waits, logged once per reason.
  private func Waiting(item: ref<TandemWorldItem>, why: Int32, text: String) -> Void {
    if item.waiting != why {
      item.waiting = why;
      TandemNative.Log(s"loot: world item \(item.id): its copy waits (\(text))");
    }
  }

  // A remote player's puppet: the dropper's, else anyone's.
  private func HolderFor(dropper: Uint32) -> ref<GameObject> {
    let system = GameInstance.GetScriptableSystemsContainer(this.GetGameInstance()).Get(n"TandemSystem") as TandemSystem;
    if !IsDefined(system) {
      return null;
    }
    let holder = system.PuppetOf(dropper);
    let p = 1u;
    while !IsDefined(holder) && p <= 8u {
      if p != this.m_you {
        holder = system.PuppetOf(p);
      }
      p += 1u;
    }
    return holder;
  }

  // The session is over. A guest: copies of the others' drops were the
  // host's world and go. Its own drops are the host's world items too,
  // which the host keeps (for late joiners, and anyone to take): what is
  // left in our own bag goes with the session, else it was there twice once
  // we keep our world (no trip home: host_world off, a new V's join, a
  // join's save that failed), one for us and one for the host; but not a
  // drop the host never numbered (its record full, or the session gone
  // first): it is in our world alone. The host keeps every bag, its own and
  // its copies of the guests' (until pass 6 it emptied those: a guest's
  // drop nobody had picked up, a can it paid for, was then in no world).
  private func EndSession() -> Void {
    let left = 0;
    for item in this.m_items {
      if !this.m_host && !(item.ownDrop && item.id == 0u) {
        let object = this.ObjectOf(item);
        if !IsDefined(object) && IsDefined(this.FirstLeft(item)) && ArraySize(this.m_leftover) < 64 {
          // Out of our world now: emptied when it comes back (Leftovers).
          item.entity = EntityID.FromHash(0ul);
          ArrayPush(this.m_leftover, item);
        }
        for stack in item.stacks {
          if !stack.taken {
            let removed = this.RemoveFrom(object, stack, stack.quantity);
            if item.ownDrop {
              left += removed;
            }
          }
        }
      }
    }
    if left > 0 {
      TandemNative.Log(s"loot: session over, \(left) item(s) of our own drops stay in the host's world, not in ours");
    }
    TandemNative.Log(s"loot: session over, \(ArraySize(this.m_items)) world item(s) forgotten");
    ArrayClear(this.m_items);
    ArrayClear(this.m_seen);
    // A gift that never arrived is not on its way any more: a later loot of
    // the same item is ours, not swallowed as co-op's.
    ArrayClear(this.m_giving);
    this.m_hadRead = false;
    // What co-op gave is ours now: a later session's loot of it is news to
    // its partner, not a second copy.
    ArrayClear(this.m_given);
  }

  // A bag of a session that ended, back in our world: a loot object that
  // appeared within 3 m of where it lay holding its first stack left (as
  // Bind finds one) has what is left of its stacks taken out.
  // script logic: the engine's reads (the bags seen, their contents) to
  // find each one again, as Bind; no rule.
  private func Leftovers() -> Void {
    if ArraySize(this.m_leftover) == 0 {
      return;
    }
    let now = this.Now();
    let kept: array<ref<TandemLootSeen>>;
    for seen in this.m_seen {
      if now - seen.at < 15.0 {
        ArrayPush(kept, seen);
      }
    }
    this.m_seen = kept;
    let i = ArraySize(this.m_leftover) - 1;
    while i >= 0 {
      let item = this.m_leftover[i];
      let first = this.FirstLeft(item);
      let found: ref<GameObject>;
      if IsDefined(first) {
        for seen in this.m_seen {
          let object = GameInstance.FindEntityByID(this.GetGameInstance(), seen.id) as GameObject;
          if IsDefined(object) && Vector4.Distance(object.GetWorldPosition(), item.position) < 3.0 && this.CountIn(object, first) > 0 {
            found = object;
          }
        }
      }
      if !IsDefined(first) || IsDefined(found) {
        let removed = 0;
        for stack in item.stacks {
          if !stack.taken {
            stack.taken = true;
            removed += this.RemoveFrom(found, stack, stack.quantity);
          }
        }
        TandemNative.Log(s"loot: world item \(item.id) of the session before is back in our world: \(removed) item(s) taken out (the host's world keeps them)");
        ArrayErase(this.m_leftover, i);
      }
      i -= 1;
    }
  }

  // Every stack gone: nothing left to track.
  private func Forget(item: ref<TandemWorldItem>) -> Void {
    if IsDefined(this.FirstLeft(item)) {
      return;
    }
    for stack in item.stacks {
      if stack.ours && !stack.taken {
        // Our claim is still to send, or its answer still to come: forgotten
        // now, a race lost to a claim the host took first was never given
        // back (both kept the stack, pass 6).
        return;
      }
    }
    ArrayRemove(this.m_items, item);
  }

  // ---- proxy corpses (Npcs.reds) ----

  // A guest's proxy was just killed: its corpse is checked once its death
  // has rolled its loot (well before the game lets anyone loot it, 2 s).
  public static func Corpse(game: GameInstance, id: EntityID) -> Void {
    let check = new TandemCorpseCheck();
    check.game = game;
    check.id = id;
    GameInstance.GetDelaySystem(game).DelayCallback(check, 1.0, false);
  }

  // A body of before our own save's load, shown again in our new world: what
  // it still holds is not known here, and our V may have looted it before that
  // save, so it is shown empty. (Kept, an iconic of our own looting, noted
  // nowhere, would come once more at each load, and go on to each partner; a
  // quest's prop too. Its owner's own body holds what nobody took.)
  // What the session's list says is left of it comes back in (SharedLoot.reds).
  public static func Emptied(game: GameInstance, id: EntityID) -> Void {
    let loot = TandemLoot.Get(game);
    if IsDefined(loot) && IsDefined(loot.m_shared) {
      loot.m_shared.Empties(id, loot.Now());
    }
    let check = new TandemCorpseCheck();
    check.game = game;
    check.id = id;
    check.emptied = true;
    GameInstance.GetDelaySystem(game).DelayCallback(check, 1.0, false);
  }

  // How many things a body holds (-1: it is not here).
  public static func Held(game: GameInstance, id: EntityID) -> Int32 {
    let body = GameInstance.FindEntityByID(game, id) as ScriptedPuppet;
    if !IsDefined(body) {
      return -1;
    }
    let items: array<wref<gameItemData>>;
    GameInstance.GetTransactionSystem(game).GetItemList(body, items);
    return ArraySize(items);
  }

  public static func Empty(game: GameInstance, id: EntityID) -> Void {
    let body = GameInstance.FindEntityByID(game, id) as ScriptedPuppet;
    if IsDefined(body) {
      GameInstance.GetTransactionSystem(game).RemoveAllItems(body);
      ScriptedPuppet.EvaluateLootQualityByTask(body);
      TandemNative.Log(s"loot: a body our V may have looted already, \(TandemNames.Of(body.GetRecordID())), is shown empty");
    }
  }

  public static func CheckCorpse(game: GameInstance, id: EntityID) -> Void {
    let body = GameInstance.GetDynamicEntitySystem().GetEntity(id) as ScriptedPuppet;
    if !IsDefined(body) {
      return;
    }
    // Rolled by its death (NPCPuppet.OnIncapacitated, ProcessLoot), as any
    // corpse's; if not, rolled now the way a corpse loaded from a save is.
    let rolled = body.WasLootGenerated();
    if !rolled {
      body.GenerateLoot();
    }
    // Quest and important items stay: whoever loots one, every V gets it.
    let items: array<wref<gameItemData>>;
    GameInstance.GetTransactionSystem(game).GetItemList(body, items);
    let important = 0;
    for data in items {
      if TandemLoot.Important(data) {
        important += 1;
      }
    }
    ScriptedPuppet.EvaluateLootQualityByTask(body);
    TandemNative.Log(s"loot: proxy corpse \(TandemNames.Of(body.GetRecordID())): \(ArraySize(items)) item(s)\(rolled ? "" : " (rolled here: its death rolled none)"), \(important) important");
  }

  // A dead proxy is going (the host's body went): what it still holds is
  // left as a loot bag where it lay, as vanilla does for a disposed body.
  // True: it is deleted a moment later, once the bag is out.
  public static func LeaveCorpse(game: GameInstance, id: EntityID) -> Bool {
    let body = GameInstance.GetDynamicEntitySystem().GetEntity(id) as ScriptedPuppet;
    if !IsDefined(body) || !body.IsDead() || !body.WasLootGenerated() || RPGManager.IsInventoryEmpty(body) {
      return false;
    }
    body.DropLootBag();
    let loot = TandemLoot.Get(game);
    if IsDefined(loot) && IsDefined(loot.m_shared) {
      loot.m_shared.Bagged(id, body.GetWorldPosition(), loot.Now());
    }
    let later = new TandemDeleteLater();
    later.id = id;
    GameInstance.GetDelaySystem(game).DelayCallback(later, 1.0, false);
    TandemNative.Log(s"loot: proxy corpse \(TandemNames.Of(body.GetRecordID())) gone, its loot left as a bag");
    return true;
  }

  // ---- quest and important items: every player's ----

  // Quest items (tag Quest: quest items, their keys and shards) and
  // keycards, wherever they came from (a quest's item bought at a shop is
  // still the quest's, as QuestProp says), and iconic items (the
  // IsItemIconic stat) not bought at a vendor.
  public static func Important(data: wref<gameItemData>) -> Bool {
    if !IsDefined(data) {
      return false;
    }
    if data.HasTag(n"Quest") || Equals(RPGManager.GetItemType(data.GetID()), gamedataItemType.Gen_Keycard) {
      return true;
    }
    return RPGManager.IsItemIconic(data) && !data.HasStatData(gamedataStatType.ItemPurchasedAtVendor);
  }

  // Something came into our V's inventory (PlayerPuppet wrap below).
  // From the inventory's own callback, which may run beside the script
  // tick: it only reads and queues (TandemObjectKind.ItemAdded); the loot
  // tick acts (TakeAdded). Until pass 6 it wrote m_giving and the story's
  // session items in place, while the tick pushed into m_giving.
  public static func Added(owner: ref<GameObject>, id: ItemID, data: wref<gameItemData>) -> Void {
    if TandemNative.You() == 0u && !TandemRecord.Loot() || !IsDefined(owner) || !TandemLoot.Important(data) {
      return;
    }
    let player = GetPlayer(owner.GetGame());
    if !IsDefined(player) || owner.GetEntityID() != player.GetEntityID() {
      return;
    }
    let strong: ref<gameItemData> = data;
    TandemStreaming.QueueObject(TandemObjectKind.ItemAdded(), strong, Cast<Float>(data.GetQuantity()), TandemLoot.QuestProp(data) ? 1.0 : 0.0);
  }

  // The important items come into our V's inventory since the last tick:
  // each one our V still holds is ours (OurImportant). One gone again since
  // is news of nothing, but a co-op gift's arrival all the same: a copy of
  // another's bag dropped through our V (SpawnCopies) passes through our
  // inventory into the bag within the tick, and its gift is taken off
  // m_giving as when this ran in the callback.
  // script logic: reads the queue and our V's pack; whose an item is, is its
  // id's (Returns) and OurImportant's.
  private func TakeAdded(you: Uint32) -> Void {
    let added = TandemStreaming.TakeObjects(TandemObjectKind.ItemAdded());
    if you == 0u {
      // Solo: the recorder's (recorder_full), else nobody's.
      this.RecordAdded(added);
      return;
    }
    let player = GetPlayer(this.GetGameInstance());
    if !IsDefined(player) {
      return;
    }
    let ts = GameInstance.GetTransactionSystem(this.GetGameInstance());
    if !this.m_hadRead {
      this.m_hadRead = true;
      this.ReadHad(player, added);
    }
    for queued in added {
      let back = queued.object as TandemItemBack;
      if IsDefined(back) {
        this.Had(back.id);
      }
      let data = queued.object as gameItemData;
      if IsDefined(data) {
        if ts.HasItem(player, data.GetID()) {
          if this.Returns(data.GetID()) {
            // (No gift of that record is still on its way: this is it.)
            ArrayRemove(this.m_giving, ItemID.GetTDBID(data.GetID()));
            TandemNative.LogDebug(s"loot: \(TandemNames.Of(ItemID.GetTDBID(data.GetID()))) is our V's own, back: no news");
          } else {
            this.OurImportant(data.GetID(), Cast<Int32>(queued.a), false, queued.b > 0.0);
            if ts.HasItem(player, data.GetID()) {
              this.Had(data.GetID());
            }
          }
        } else if ArrayContains(this.m_giving, ItemID.GetTDBID(data.GetID())) {
          ArrayRemove(this.m_giving, ItemID.GetTDBID(data.GetID()));
        }
      }
    }
  }

  // The important items our V has as the session begins, but those that came
  // in since (`added`), which are news.
  private func ReadHad(player: ref<GameObject>, added: array<TandemQueuedObject>) -> Void {
    let fresh: array<ItemID>;
    for queued in added {
      let data = queued.object as gameItemData;
      if IsDefined(data) {
        ArrayPush(fresh, data.GetID());
      }
    }
    let items: array<wref<gameItemData>>;
    GameInstance.GetTransactionSystem(this.GetGameInstance()).GetItemList(player, items);
    for item in items {
      if TandemLoot.Important(item) && !ArrayContains(fresh, item.GetID()) {
        this.Had(item.GetID());
      }
    }
  }

  // Unique items alone: a quest's item has its record's one id, and a second
  // of them is as much news as the first.
  private func Had(id: ItemID) -> Void {
    if TandemLoot.IsUnique(id) && !ArrayContains(this.m_had, id) {
      ArrayPush(this.m_had, id);
    }
  }

  private static func IsUnique(id: ItemID) -> Bool {
    return Equals(ItemID.GetStructure(id), gamedataItemStructure.Unique);
  }

  // An item our V had before, or one out of a bag a V dropped: nobody's new
  // loot, and no second copy of a gift to take back out.
  private func Returns(id: ItemID) -> Bool {
    if !TandemLoot.IsUnique(id) {
      return false;
    }
    if ArrayContains(this.m_had, id) {
      return true;
    }
    for item in this.m_items {
      for stack in item.stacks {
        if stack.seed != 0u && stack.record == ItemID.GetTDBID(id) && stack.seed == ItemID.GetRngSeed(id) {
          return true;
        }
      }
    }
    return false;
  }

  // Our V takes `item` back from where it put it (the stash, a car's trunk, a
  // weapons check): said before it moves. Any thread: it only queues.
  public static func Back(item: wref<gameItemData>) -> Void {
    if TandemNative.You() == 0u || !TandemLoot.Important(item) {
      return;
    }
    let back = new TandemItemBack();
    back.id = item.GetID();
    TandemStreaming.QueueObject(TandemObjectKind.ItemAdded(), back, 0.0, 0.0);
  }

  // A quest's prop: tagged Quest, or a keycard. The game's quests test a V's
  // inventory for these (engine/story.md §13.29); an iconic is not one.
  public static func QuestProp(data: wref<gameItemData>) -> Bool {
    if !IsDefined(data) || RPGManager.IsItemIconic(data) {
      return false;
    }
    return data.HasTag(n"Quest") || Equals(RPGManager.GetItemType(data.GetID()), gamedataItemType.Gen_Keycard);
  }

  // `prop`: a quest prop (QuestProp), which a guest holds for the session
  // only: noted for the story's leave (Story.reds, session items) when the
  // copy is kept, never for a second copy taken back out.
  private func OurImportant(id: ItemID, quantity: Int32, forced: Bool, prop: Bool) -> Void {
    let record = ItemID.GetTDBID(id);
    let player = GetPlayer(this.GetGameInstance());
    let story = TandemStorySystem.Get(this.GetGameInstance());
    // Co-op's own gift arriving.
    if !forced && ArrayContains(this.m_giving, record) {
      ArrayRemove(this.m_giving, record);
      if prop && IsDefined(story) {
        story.NoteSessionItem(record, quantity, true);
      }
      return;
    }
    // Apart, our own world's gigs run: their props are our quest's alone (sent
    // to the host, its V had a gig's item it could never drop), and never the
    // second copy of the host's.
    if !forced && prop && IsDefined(story) && story.IsGuest() && story.Apart() {
      TandemNative.Log(s"loot: we got \(TandemNames.Of(record)) x\(quantity) apart: our own quest's");
      return;
    }
    // A second copy of what co-op gave us (the corpse's own, looted later).
    if !forced && ArrayContains(this.m_given, record) {
      let owned = new TandemWorldStack();
      owned.record = record;
      if this.CountIn(player, owned) > quantity {
        GameInstance.GetTransactionSystem(this.GetGameInstance()).RemoveItem(player, id, quantity);
        TandemNative.Log(s"loot: \(TandemNames.Of(record)) is ours already (co-op): the second copy taken out");
      } else if prop && IsDefined(story) {
        // Co-op's copy is gone meanwhile: this one is the session's.
        story.NoteSessionItem(record, quantity, false);
      }
      return;
    }
    if prop && IsDefined(story) {
      story.NoteSessionItem(record, quantity, false);
    }
    let stack = TandemLoot.StackOf(id, quantity);
    TandemNative.SendSharedItem(0, 0u, stack.record, stack.seed, stack.quantity);
    TandemNative.Log(s"loot: we got \(TandemNames.Of(record)) x\(quantity): every player gets it");
  }

  // Another V got an important item: ours too, unless we have one.
  private func SharedLooted(event: TandemLootEvent) -> Void {
    let player = GetPlayer(this.GetGameInstance());
    let owned = new TandemWorldStack();
    owned.record = event.record;
    let name = this.NameOf(event.player);
    // From a mod our game lacks (said on screen): theirs alone.
    if !TDBID.IsValid(event.record) {
      TandemNative.Log(s"loot: \(name) looted an item our game does not have: not given");
      TandemDegraded.Fallback("record substituted", s"\(name) looted an item our game does not have: not given");
      return;
    }
    if this.CountIn(player, owned) > 0 {
      TandemNative.Log(s"loot: \(name) looted \(TandemNames.Of(event.record)): we have it already");
      return;
    }
    let stack = new TandemWorldStack();
    stack.record = event.record;
    stack.seed = event.seed;
    stack.quantity = event.quantity;
    ArrayPush(this.m_given, event.record);
    ArrayPush(this.m_giving, event.record);
    let ok = GameInstance.GetTransactionSystem(this.GetGameInstance()).GiveItem(player, TandemLoot.ItemOf(stack), Max(event.quantity, 1));
    TandemNative.Log(s"loot: \(name) looted \(TandemNames.Of(event.record)) x\(event.quantity): given to our V (\(ok))");
  }

  // Guest: an important item on the host's corpse of NPC `id`: on our proxy
  // corpse too, to be looted where the host would.
  private func SharedOnCorpse(event: TandemLootEvent) -> Void {
    let system = GameInstance.GetScriptableSystemsContainer(this.GetGameInstance()).Get(n"TandemSystem") as TandemSystem;
    let body: ref<ScriptedPuppet>;
    if IsDefined(system) {
      // (A native proxy, our own body handed over in place, is no spawned entity.)
      let npcs = system.NpcsSync();
      body = IsDefined(npcs) ? npcs.ProxyBody(system.ProxyOfNpc(event.id)) as ScriptedPuppet : null;
    }
    if !IsDefined(body) || !TDBID.IsValid(event.record) {
      TandemNative.Log(s"loot: \(TandemNames.Of(event.record)) on npc \(event.id)'s corpse: no proxy of it here, or not in our game");
      return;
    }
    let owned = new TandemWorldStack();
    owned.record = event.record;
    if this.CountIn(body, owned) == 0 {
      let stack = new TandemWorldStack();
      stack.record = event.record;
      stack.seed = event.seed;
      stack.quantity = event.quantity;
      GameInstance.GetTransactionSystem(this.GetGameInstance()).GiveItem(body, TandemLoot.ItemOf(stack), Max(event.quantity, 1));
      ScriptedPuppet.EvaluateLootQualityByTask(body);
    }
    TandemNative.Log(s"loot: \(TandemNames.Of(event.record)) put on our proxy corpse of npc \(event.id)");
  }

  // Host: one of our NPCs died; a moment later, once its loot is rolled,
  // its quest items go on the guests' proxy corpses too (the rest is its list).
  public static func HostCorpse(game: GameInstance, id: EntityID, npc: Uint32) -> Void {
    let check = new TandemHostCorpseCheck();
    check.game = game;
    check.id = id;
    check.npc = npc;
    GameInstance.GetDelaySystem(game).DelayCallback(check, 1.5, false);
  }

  public static func CheckHostCorpse(game: GameInstance, id: EntityID, npc: Uint32) -> Void {
    let body = GameInstance.FindEntityByID(game, id) as ScriptedPuppet;
    if !IsDefined(body) {
      return;
    }
    let items: array<wref<gameItemData>>;
    GameInstance.GetTransactionSystem(game).GetItemList(body, items);
    for data in items {
      if IsDefined(data) && TandemSharedLoot.Quests(data) {
        let stack = TandemLoot.StackOf(data.GetID(), data.GetQuantity());
        TandemNative.SendSharedItem(1, npc, stack.record, stack.seed, stack.quantity);
        TandemNative.Log(s"loot: npc \(npc)'s corpse holds \(TandemNames.Of(stack.record)): on the guests' proxies too");
      }
    }
  }

  // ---- (test) tools/game.sh cmd loot ... ----

  public static func Command(game: GameInstance, command: String) -> Void {
    let loot = TandemLoot.Get(game);
    if IsDefined(loot) {
      loot.Run(command);
    }
  }

  private func Run(command: String) -> Void {
    let game = this.GetGameInstance();
    let player = GetPlayer(game);
    if !IsDefined(player) {
      return;
    }
    if StrBeginsWith(command, "loot drop ") {
      // Drop N of a record from our inventory (given first if we have none),
      // the way the inventory menu does.
      let rest = StrAfterFirst(command, "drop ");
      let name = StrContains(rest, " ") ? StrBeforeFirst(rest, " ") : rest;
      let count = StrContains(rest, " ") ? StringToInt(StrAfterFirst(rest, " "), 1) : 1;
      let record = TDBID.Create(name);
      let ts = GameInstance.GetTransactionSystem(game);
      let id = this.FindItem(player, record);
      if !ItemID.IsValid(id) || ts.GetItemQuantity(player, id) < count {
        ts.GiveItem(player, ItemID.FromTDBID(record), count);
        id = this.FindItem(player, record);
      }
      let entry: ItemModParams;
      entry.itemID = id;
      entry.quantity = count;
      let queue: array<ItemModParams>;
      ArrayPush(queue, entry);
      let shared = TandemLoot.DropShared(player, queue);
      if !shared && TandemNative.You() == 0u {
        // Solo (the recorder's, recorder_full): vanilla's drop, as the menu's.
        RPGManager.DropManyItems(game, player, queue);
      }
      TandemNative.Log(s"loot drop: \(name) x\(count), shared \(shared)");
    } else if Equals(command, "loot near") || Equals(command, "loot goto") || Equals(command, "loot empty") || StrBeginsWith(command, "loot body") || StrBeginsWith(command, "loot put ") {
      // (test) The nearest container or body, one loot for every player.
      this.m_shared.Run(command, player);
    } else if Equals(command, "loot puppet drop") {
      // (test) A partner's puppet lets its gun fall (PuppetGuns).
      let system = GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemSystem") as TandemSystem;
      TandemNative.Log(s"loot puppet drop: \(system.DropPuppetGun())");
    } else if StrBeginsWith(command, "loot share ") {
      // As if our V had looted an important item: given here, then shared.
      let record = TDBID.Create(StrAfterFirst(command, "share "));
      let id = ItemID.FromTDBID(record);
      ArrayPush(this.m_giving, record);
      GameInstance.GetTransactionSystem(game).GiveItem(player, id, 1);
      // (Its arrival above noted it if it is a quest prop: m_giving.)
      this.OurImportant(id, 1, true, false);
    } else if Equals(command, "loot take") {
      // Take everything from the nearest world item's bag, as "take all".
      let best: ref<TandemWorldItem>;
      let bestDistance = 6.0;
      for item in this.m_items {
        let object = this.ObjectOf(item);
        if IsDefined(object) && IsDefined(this.FirstLeft(item)) {
          let distance = Vector4.Distance(object.GetWorldPosition(), player.GetWorldPosition());
          if distance < bestDistance {
            best = item;
            bestDistance = distance;
          }
        }
      }
      if IsDefined(best) {
        let first = this.FirstLeft(best);
        let bag = this.ObjectOf(best);
        let before = this.CountIn(bag, first);
        let had = this.CountIn(player, first);
        let ok = GameInstance.GetTransactionSystem(game).TransferAllItems(bag, player);
        TandemNative.Log(s"loot take: world item \(best.id), \(ok) (bag \(before) -> \(this.CountIn(bag, first)), ours \(had) -> \(this.CountIn(player, first)))");
      } else {
        TandemNative.Log("loot take: no world item within 6 m");
      }
    } else if Equals(command, "loot vend") {
      // Buy the first item the nearest vending machine (within 6 m) sells,
      // as its screen's purchase does.
      let devices = TandemDevices.Get(game);
      let best = IsDefined(devices) ? devices.NearestOf("vending", 6.0) as VendingMachine : null;
      if !IsDefined(best) {
        TandemNative.Log("loot vend: no vending machine within 6 m");
        return;
      }
      let vendor = MarketSystem.GetInstance(game).GetVendor(best);
      let stock: array<SItemStack>;
      if IsDefined(vendor) {
        stock = vendor.GetItemsForSale(false);
      }
      if ArraySize(stock) == 0 {
        TandemNative.Log(s"loot vend: machine \(TandemNative.EntityHex(best.GetEntityID())) sells nothing");
        return;
      }
      let id = stock[0].itemID;
      best.TandemBuy(id);
      TandemNative.Log(s"loot vend: bought \(TandemNames.Of(ItemID.GetTDBID(id))) at machine \(TandemNative.EntityHex(best.GetEntityID())), \(Vector4.Distance(best.GetWorldPosition(), player.GetWorldPosition())) m away, money \(TandemLoot.Money(game))");
    } else if Equals(command, "loot corpse") {
      // The nearest dead proxy's loot.
      let entities = GameInstance.GetDynamicEntitySystem();
      let best: ref<ScriptedPuppet>;
      let bestDistance = 30.0;
      for entity in entities.GetTagged(n"Tandem.Proxy") {
        let body = entity as ScriptedPuppet;
        if IsDefined(body) && body.IsDead() {
          let distance = Vector4.Distance(body.GetWorldPosition(), player.GetWorldPosition());
          if distance < bestDistance {
            best = body;
            bestDistance = distance;
          }
        }
      }
      if IsDefined(best) {
        let items: array<wref<gameItemData>>;
        GameInstance.GetTransactionSystem(game).GetItemList(best, items);
        TandemNative.Log(s"loot corpse: \(TandemNames.Of(best.GetRecordID())) \(bestDistance) m away, loot rolled \(best.WasLootGenerated()), looted \(best.IsLooted()), \(ArraySize(items)) item(s)");
        for data in items {
          if IsDefined(data) {
            TandemNative.Log(s"loot corpse:   \(TandemNames.Of(ItemID.GetTDBID(data.GetID()))) x\(data.GetQuantity())\(data.HasTag(n"Quest") ? " (quest)" : "")");
          }
        }
      } else {
        TandemNative.Log("loot corpse: no dead proxy within 30 m");
      }
    } else {
      TandemNative.Log(s"loot: \(ArraySize(this.m_items)) world item(s)");
      for item in this.m_items {
        let left = 0;
        for stack in item.stacks {
          if !stack.taken {
            left += 1;
          }
        }
        TandemNative.Log(s"loot:   \(item.id) from player \(item.dropper)\(item.ownDrop ? " (ours)" : "")\(EntityID.IsDefined(item.machine) ? s" machine \(TandemNative.EntityHex(item.machine))" : ""): \(left)/\(ArraySize(item.stacks)) stack(s) left, found \(EntityID.IsDefined(item.entity)), \(Vector4.Distance(item.position, player.GetWorldPosition())) m away");
      }
    }
  }

  // ---- helpers ----

  // A stack as the protocol knows it: record, and the seed of a unique item
  // (its stats: the same in every game's copy).
  public static func StackOf(id: ItemID, quantity: Int32) -> ref<TandemWorldStack> {
    let stack = new TandemWorldStack();
    stack.record = ItemID.GetTDBID(id);
    stack.seed = Equals(ItemID.GetStructure(id), gamedataItemStructure.Unique) ? ItemID.GetRngSeed(id) : 0u;
    stack.quantity = quantity;
    return stack;
  }

  public static func ItemOf(stack: ref<TandemWorldStack>) -> ItemID {
    return stack.seed != 0u ? ItemID.CreateFromSeedWithOffset(stack.record, stack.seed, 0) : ItemID.FromTDBID(stack.record);
  }

  private func Matches(data: wref<gameItemData>, stack: ref<TandemWorldStack>) -> Bool {
    let id = data.GetID();
    return ItemID.GetTDBID(id) == stack.record && (stack.seed == 0u || ItemID.GetRngSeed(id) == stack.seed);
  }

  // How many of a stack's item an inventory holds (0 when it has no inventory).
  private func CountIn(object: ref<GameObject>, stack: ref<TandemWorldStack>) -> Int32 {
    if !IsDefined(object) {
      return 0;
    }
    let items: array<wref<gameItemData>>;
    GameInstance.GetTransactionSystem(this.GetGameInstance()).GetItemList(object, items);
    let count = 0;
    for data in items {
      if IsDefined(data) && this.Matches(data, stack) {
        count += data.GetQuantity();
      }
    }
    return count;
  }

  // Takes up to `amount` of a stack's item out of an inventory; how many.
  public func RemoveFrom(object: ref<GameObject>, stack: ref<TandemWorldStack>, amount: Int32) -> Int32 {
    if !IsDefined(object) {
      return 0;
    }
    let ts = GameInstance.GetTransactionSystem(this.GetGameInstance());
    let items: array<wref<gameItemData>>;
    ts.GetItemList(object, items);
    let removed = 0;
    for data in items {
      if removed < amount && IsDefined(data) && this.Matches(data, stack) {
        let take = Min(amount - removed, data.GetQuantity());
        if ts.RemoveItem(object, data.GetID(), take) {
          removed += take;
        }
      }
    }
    return removed;
  }

  // A stack's item in an inventory (null: none).
  public func DataOf(object: ref<GameObject>, stack: ref<TandemWorldStack>) -> wref<gameItemData> {
    let items: array<wref<gameItemData>>;
    if IsDefined(object) {
      GameInstance.GetTransactionSystem(this.GetGameInstance()).GetItemList(object, items);
    }
    for data in items {
      if IsDefined(data) && this.Matches(data, stack) {
        return data;
      }
    }
    return null;
  }

  private func FindItem(object: ref<GameObject>, record: TweakDBID) -> ItemID {
    let items: array<wref<gameItemData>>;
    GameInstance.GetTransactionSystem(this.GetGameInstance()).GetItemList(object, items);
    for data in items {
      if IsDefined(data) && ItemID.GetTDBID(data.GetID()) == record {
        return data.GetID();
      }
    }
    return ItemID.None();
  }

  private func FirstLeft(item: ref<TandemWorldItem>) -> ref<TandemWorldStack> {
    for stack in item.stacks {
      if !stack.taken && !stack.ours {
        return stack;
      }
    }
    return null;
  }

  private func ObjectOf(item: ref<TandemWorldItem>) -> ref<GameObject> {
    if !EntityID.IsDefined(item.entity) {
      return null;
    }
    return GameInstance.FindEntityByID(this.GetGameInstance(), item.entity) as GameObject;
  }

  private func Find(id: Uint32) -> ref<TandemWorldItem> {
    for item in this.m_items {
      if item.id == id && id != 0u {
        return item;
      }
    }
    return null;
  }

  private func FindToken(token: Uint32) -> ref<TandemWorldItem> {
    for item in this.m_items {
      if item.ownDrop && item.token == token && item.id == 0u {
        return item;
      }
    }
    return null;
  }

  public func NameOf(player: Uint32) -> String {
    let name = TandemNative.PlayerName(player);
    return StrLen(name) > 0 ? name : s"player \(player)";
  }

}

// What a V drops from the backpack or the inventory: vanilla drops the
// queue when the menu closes; in a session it is dropped here, shared.
@wrapMethod(BackpackMainGameController)
protected cb func OnCloseMenu(userData: ref<IScriptable>) -> Bool {
  TandemNative.HookRan(n"Loot.BackpackMainGameController.OnCloseMenu");
  if TandemLoot.DropShared(this.m_player, this.m_itemDropQueue) {
    ArrayClear(this.m_itemDropQueue);
  }
  return wrappedMethod(userData);
}

@wrapMethod(gameuiInventoryGameController)
protected cb func OnCloseMenu(userData: ref<IScriptable>) -> Bool {
  TandemNative.HookRan(n"Loot.gameuiInventoryGameController.OnCloseMenu");
  let logic = this.m_itemModeLogicController;
  if IsDefined(logic) && TandemLoot.DropShared(this.m_player, logic.m_itemDropQueue) {
    ArrayClear(logic.m_itemDropQueue);
  }
  return wrappedMethod(userData);
}

// Everything that comes into our V's inventory: quest and important items
// go to every player (TandemLoot.Added).
// job thread safe: reads the event, the item's tags and the player, and
// enqueues (TandemObjectKind.ItemAdded); the loot tick acts on it.
@wrapMethod(PlayerPuppet)
protected cb func OnItemAddedToInventory(evt: ref<ItemAddedEvent>) -> Bool {
  this.TandemPackCame(evt.itemData);
  let result = wrappedMethod(evt);
  TandemLoot.Added(this, evt.itemID, evt.itemData);
  return result;
}

// What a vending machine of our game drops is shared (TandemLoot.Dispensed),
// paid for or free: told by what left its stock, as the dispense itself
// decides (vanilla takes the money first, then drops only what the stock
// had: "paid" alone shared a can that never fell). On our copy of a machine
// that plays another V's hack, no free can: those are that V's game's,
// which shares them (ours dropped its own random ones beside them). Our
// V's own purchase there still drops (paid: tandemPaid; until 2026-12-14 it
// took the money and dropped nothing).
// game thread only: called by MarketSystem.OnDispenseRequest alone, a scriptable system's request, on the script tick
@wrapMethod(Vendor)
public final func DispenseItemFromVendor(position: Vector4, opt itemID: ItemID) -> Void {
  let machine = this.m_vendorObject as VendingMachine;
  // Solo: vanilla's, recorded when the recorder records loot (Dispensed).
  if !IsDefined(machine) || TandemNative.You() == 0u && !TandemRecord.Loot() {
    wrappedMethod(position, itemID);
    return;
  }
  let by = TandemDevices.ReplayedBy(this.m_gameInstance, machine.GetEntityID());
  if by != 0u && !this.tandemPaid {
    TandemNative.LogDebug(s"loot: machine \(TandemNative.EntityHex(machine.GetEntityID())) plays player \(by)'s hack: its cans are that game's");
    return;
  }
  let before = this.GetStock();
  wrappedMethod(position, itemID);
  let after = this.GetStock();
  TandemLoot.Dispensed(machine, TandemLoot.Fell(before, after), 1, position);
}

// A stack a quest makes a machine pay out (DispenseStackOfItems: the city
// scene mws_cc_01, whose phase is the story's and runs on one game, the
// host's: tools/exceptions.py DISPENSES): shared the same way, when it
// fell, by the dispense's own test (final-2.51.reds 106187: a stock, and
// the item in it or `bypassStock`).
// game thread only: called by MarketSystem.OnDispenseStackRequest alone, a scriptable system's request, on the script tick
@wrapMethod(Vendor)
public final func DispenseItemStackFromVendor(position: Vector4, itemID: ItemID, amount: Int32, opt bypassStock: Bool) -> Void {
  let machine = this.m_vendorObject as VendingMachine;
  if !IsDefined(machine) || TandemNative.You() == 0u && !TandemRecord.Loot() {
    wrappedMethod(position, itemID, amount, bypassStock);
    return;
  }
  let before = this.GetStock();
  let fell = ArraySize(before) > 0 && (bypassStock || TandemLoot.Stocked(before, itemID) > 0);
  wrappedMethod(position, itemID, amount, bypassStock);
  if fell {
    TandemLoot.Dispensed(machine, itemID, amount, position);
  }
}

// The dispense under way is a purchase our V paid for (OnDispenseRequest's
// shouldPay), not a free can.
@addField(Vendor)
public let tandemPaid: Bool;

// game thread only: a scriptable system's request, handled on the script tick
@wrapMethod(MarketSystem)
private final func OnDispenseRequest(request: ref<DispenseRequest>) -> Void {
  let vendor = IsDefined(request.owner) ? this.GetOrAddVendor(request.owner) : null;
  if IsDefined(vendor) {
    vendor.tandemPaid = request.shouldPay;
  }
  wrappedMethod(request);
  if IsDefined(vendor) {
    vendor.tandemPaid = false;
  }
}

// Another V's purchase on our copy of the machine: dropped as the machine
// drops a sale (Vendor.DispenseItemFromVendor), from the machine's own
// inventory, with its fall's sound; its stock and our money untouched.
@addMethod(VendingMachine)
public func TandemDropCopy(id: ItemID, quantity: Int32, position: Vector4) -> Void {
  let game = this.GetGame();
  GameInstance.GetTransactionSystem(game).GiveItem(this, id, quantity);
  if quantity == 1 {
    GameInstance.GetLootManager(game).SpawnItemDrop(this, id, position);
  } else {
    // A stack, as Vendor.DispenseItemStackFromVendor drops one (its bag
    // name left out: the default, n"None").
    let drop: array<DropInstruction>;
    ArrayPush(drop, DropInstruction.Create(id, quantity));
    GameInstance.GetLootManager(game).SpawnItemDropOfManyItems(this, drop, n"None", position);
  }
  this.PlayItemFall();
}

// (test) `loot vend`: our V buys `id` as the machine's screen does.
@addMethod(VendingMachine)
public func TandemBuy(id: ItemID) -> Void {
  this.DelayVendingMachineEvent(1.0, false, true, id);
}
