// One loot for every player (SharedLoot.reds): what a game says of its copy
// of a thing, and what it does to it. Whose the list is and what is a take
// are core's (tests/loot_test.cpp); the shelf is played here.

// The shelf: what the script said of each look, and what it is to do.
public class VmShelf {
  public let said: String;
  public let settled: Int32;
  public let wants: array<TandemShelfWant>;
  public let backs: array<TandemShelfBack>;
  public let hides: Bool;

  public static func Get() -> ref<VmShelf> {
    return TandemVmGet("shelf") as VmShelf;
  }
}

public abstract class VmStubsSharedLoot {
  public static func TandemShelf_Look(kind: Int32, id: Uint64, own: Bool, body: Bool, loose: Bool, inReach: Bool) -> Void {
    let shelf = VmShelf.Get();
    shelf.said += s"\(kind):\(id)\(own ? " own" : "")\(body ? " body" : "")\(loose ? " loose" : "")\(inReach ? " near" : ""):";
  }

  public static func TandemShelf_Item(record: TweakDBID, seed: Uint32, quantity: Int32, everyones: Bool) -> Bool {
    let shelf = VmShelf.Get();
    shelf.said += s" \(TDBID.ToStringDEBUG(record)) x\(quantity)\(everyones ? " everyone's" : "")";
    return false;
  }

  public static func TandemShelf_See() -> Int32 {
    let shelf = VmShelf.Get();
    shelf.said += "; ";
    return ArraySize(shelf.wants);
  }

  public static func TandemShelf_WantAt(index: Int32) -> TandemShelfWant {
    return VmShelf.Get().wants[index];
  }

  public static func TandemShelf_Settled() -> Void {
    let shelf = VmShelf.Get();
    shelf.settled += 1;
    ArrayClear(shelf.wants);
  }

  public static func TandemShelf_LookAt(kind: Int32, id: Uint64, metres: Float) -> Int32 {
    return metres < 6.0 ? 2 : metres < 30.0 ? 1 : 0;
  }

  public static func TandemShelf_Left(kind: Int32, id: Uint64) -> Int32 {
    return -1;
  }

  public static func TandemShelf_StateOf(kind: Int32, id: Uint64) -> Int32 {
    return 2;
  }

  public static func TandemShelf_Hides(kind: Int32, id: Uint64) -> Bool {
    return VmShelf.Get().hides;
  }

  public static func TandemShelf_TakeBacks() -> array<TandemShelfBack> {
    let shelf = VmShelf.Get();
    let backs = shelf.backs;
    ArrayClear(shelf.backs);
    return backs;
  }

  public static func TandemShelf_FellFrom(held: Bool, ammo: Bool, metres: Float, sinceFall: Float) -> Float {
    return held ? 0.0 : -1.0;
  }
}

// What each thing holds.
public class VmThings extends TransactionSystem {
  public let owners: array<EntityID>;
  public let items: array<ref<VmThingItem>>;

  public func Put(owner: EntityID, id: ItemID, quantity: Int32, ofQuest: Bool, iconic: Bool) -> Void {
    let data = new VmThingItem();
    data.vmId = id;
    data.vmType = gamedataItemType.Gen_Misc;
    data.vmIconic = iconic ? 1.0 : 0.0;
    data.vmQuantity = quantity;
    if ofQuest {
      ArrayPush(data.vmTags, n"Quest");
    }
    ArrayPush(this.owners, owner);
    ArrayPush(this.items, data);
  }

  public func GetItemList(obj: ref<GameObject>, out itemList: array<wref<gameItemData>>) -> Bool {
    let i = 0;
    while i < ArraySize(this.owners) {
      if this.owners[i] == obj.GetEntityID() && this.items[i].vmQuantity > 0 {
        ArrayPush(itemList, this.items[i]);
      }
      i += 1;
    }
    return true;
  }

  public func GiveItem(obj: ref<GameObject>, itemID: ItemID, amount: Int32, opt dynamicTags: array<CName>) -> Bool {
    this.Put(obj.GetEntityID(), itemID, amount, false, false);
    return true;
  }

  public func GetItemData(obj: ref<GameObject>, itemID: ItemID) -> wref<gameItemData> {
    return null;
  }

  public func RemoveItem(obj: ref<GameObject>, itemID: ItemID, amount: Int32) -> Bool {
    let i = 0;
    while i < ArraySize(this.owners) {
      if this.owners[i] == obj.GetEntityID() && this.items[i].vmId == itemID && this.items[i].vmQuantity >= amount {
        this.items[i].vmQuantity -= amount;
        return true;
      }
      i += 1;
    }
    return false;
  }

  public func Holds(owner: EntityID) -> String {
    let all = "";
    let i = 0;
    while i < ArraySize(this.owners) {
      if this.owners[i] == owner && this.items[i].vmQuantity > 0 {
        all += s"\(TDBID.ToStringDEBUG(ItemID.GetTDBID(this.items[i].vmId))) x\(this.items[i].vmQuantity) ";
      }
      i += 1;
    }
    return all;
  }
}

public class VmThingItem extends VmItemData {
  public let vmQuantity: Int32;

  public func GetQuantity() -> Int32 {
    return this.vmQuantity;
  }
}

@addMethod(TandemSharedLoot)
public func VmTestPlace(id: EntityID, host: Bool, loose: Bool) -> Void {
  this.m_you = 2u;
  this.m_host = host;
  let place = this.PlaceAt(TandemLootKind.Placed(), EntityID.ToHash(id), id, 0.0);
  place.loose = loose;
}

@addMethod(TandemSharedLoot)
public func VmTestAround(now: Float) -> Void {
  let player = GetPlayer(this.m_game);
  this.Around(player, now);
  this.GiveBack(player);
}

@addMethod(TandemSharedLoot)
public func VmTestWindow() -> String {
  this.Window();
  return s"\(EntityID.ToHash(this.m_open))";
}

@addMethod(TandemSharedLoot)
public func VmTestTrim(now: Float) -> Int32 {
  this.Trim(now);
  return ArraySize(this.m_places);
}

public class TandemVmTestSharedLoot {
  private static func Begin() -> ref<TandemSharedLoot> {
    VmScene.Reset();
    TandemVmSetInt("you", 2);
    TandemVmSet("shelf", new VmShelf());
    TandemVmSet("GetTransactionSystem", new VmThings());
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let typed = new VmItemType();
    typed.vmType = gamedataItemType.Gen_Misc;
    let record = new VmItemRecord();
    record.vmType = typed;
    for name in ["Items.VmA", "Items.VmB", "Items.VmC"] {
      TandemVmSet("record:" + name, record);
    }
    let shared = new TandemSharedLoot();
    shared.Start(GetGameInstance(), new TandemLoot());
    return shared;
  }

  private static func Things() -> ref<VmThings> {
    return TandemVmGet("GetTransactionSystem") as VmThings;
  }

  private static func Box(hash: Uint64, at: Float) -> EntityID {
    let box = new GameObject();
    TandemVmPlace(box, EntityID.FromHash(hash), new Vector4(at, 0.0, 0.0, 1.0), 0.0);
    return EntityID.FromHash(hash);
  }

  // What a container holds is said, a quest's item never: it is every
  // player's its own way.
  public static func TestWhatIsSaid() -> Void {
    let shared = TandemVmTestSharedLoot.Begin();
    let box = TandemVmTestSharedLoot.Box(501ul, 3.0);
    let far = TandemVmTestSharedLoot.Box(502ul, 60.0);
    let things = TandemVmTestSharedLoot.Things();
    things.Put(box, ItemID.CreateFromSeedWithOffset(t"Items.VmA", 7u, 0), 1, false, true);
    things.Put(box, ItemID.CreateFromSeedWithOffset(t"Items.VmB", 8u, 0), 1, true, false);
    things.Put(far, ItemID.CreateFromSeedWithOffset(t"Items.VmC", 9u, 0), 1, false, false);
    shared.VmTestPlace(box, true, false);
    shared.VmTestPlace(far, true, false);
    shared.VmTestAround(1.0);
    TandemVmEqualStr(VmShelf.Get().said, "0:501 own near: Items.VmA x1 everyone's; ", "the box alone, without the quest's item");
  }

  // The list takes the place of what our game rolled; the quest's item stays.
  public static func TestTheListIsPutIn() -> Void {
    let shared = TandemVmTestSharedLoot.Begin();
    let box = TandemVmTestSharedLoot.Box(501ul, 20.0);
    let things = TandemVmTestSharedLoot.Things();
    things.Put(box, ItemID.CreateFromSeedWithOffset(t"Items.VmA", 7u, 0), 1, false, false);
    things.Put(box, ItemID.CreateFromSeedWithOffset(t"Items.VmB", 8u, 0), 1, true, false);
    shared.VmTestPlace(box, false, false);
    let shelf = VmShelf.Get();
    let give: TandemShelfWant;
    give.record = t"Items.VmC";
    give.seed = 5u;
    give.quantity = 2;
    ArrayPush(shelf.wants, give);
    let take: TandemShelfWant;
    take.how = 1;
    take.record = t"Items.VmA";
    take.seed = 7u;
    take.quantity = 1;
    ArrayPush(shelf.wants, take);
    shared.VmTestAround(1.0);
    TandemVmEqualStr(things.Holds(box), "Items.VmB x1 Items.VmC x1 Items.VmC x1 ", "the list's, each unique one by itself");
    TandemVmEqualInt(shelf.settled, 1, "said again once done");
  }

  // A race lost: out of our V's pack again, our V's other things kept.
  public static func TestARaceLost() -> Void {
    let shared = TandemVmTestSharedLoot.Begin();
    let things = TandemVmTestSharedLoot.Things();
    let pack = EntityID.FromHash(1ul);
    things.Put(pack, ItemID.CreateFromSeedWithOffset(t"Items.VmA", 7u, 0), 1, false, false);
    things.Put(pack, ItemID.CreateFromSeedWithOffset(t"Items.VmA", 8u, 0), 1, false, false);
    let back: TandemShelfBack;
    back.record = t"Items.VmA";
    back.seed = 7u;
    back.quantity = 1;
    ArrayPush(VmShelf.Get().backs, back);
    shared.VmTestAround(1.0);
    TandemVmEqualStr(things.Holds(pack), "Items.VmA x1 ", "the one it took, no other");
    TandemVmAssert(StrContains(TandemVmGetStr("logAll"), "1 given back"), "and it is said");
  }

  // A loose thing that vanished as our V stood by it was taken; a container
  // that streamed out was not.
  public static func TestGoneIsTaken() -> Void {
    let shared = TandemVmTestSharedLoot.Begin();
    let thing = TandemVmTestSharedLoot.Box(501ul, 3.0);
    TandemVmTestSharedLoot.Things().Put(thing, ItemID.CreateFromSeedWithOffset(t"Items.VmA", 7u, 0), 1, false, false);
    shared.VmTestPlace(thing, false, true);
    shared.VmTestAround(1.0);
    TandemVmRemove(GameInstance.FindEntityByID(GetGameInstance(), thing));
    shared.VmTestAround(1.25);
    shared.VmTestAround(2.5);
    TandemVmEqualStr(VmShelf.Get().said, "0:501 loose near: Items.VmA x1; 0:501 loose near:; ", "seen empty once");
  }

  // A window shut by its hook and free again before a tick saw it: said once
  // more; not again while it stays open.
  public static func TestAWindowShutBetweenTicksOpens() -> Void {
    let shared = TandemVmTestSharedLoot.Begin();
    let box = TandemVmTestSharedLoot.Box(501ul, 2.0);
    let defs = GetAllBlackboardDefs().UIInteractions;
    let board = GameInstance.GetBlackboardSystem(GetGameInstance()).Get(defs);
    let data: LootData;
    data.isActive = true;
    data.ownerId = box;
    board.SetVariant(defs.LootData, ToVariant(data), true);
    VmShelf.Get().hides = true;
    TandemVmEqualStr(shared.VmTestWindow(), "0", "its list on its way: shut");
    VmShelf.Get().hides = false;
    TandemVmEqualStr(shared.VmTestWindow(), "501", "its list here: said again");
    TandemVmEqualStr(shared.VmTestWindow(), "501", "open");
    data.isActive = false;
    board.SetVariant(defs.LootData, ToVariant(data), true);
    TandemVmEqualStr(shared.VmTestWindow(), "0", "our V looks away: the next is said too");
  }

  // Alone, what left our world is forgotten, what is in it kept.
  public static func TestGoneThingsForgottenAlone() -> Void {
    let shared = TandemVmTestSharedLoot.Begin();
    let gone = TandemVmTestSharedLoot.Box(501ul, 3.0);
    let here = TandemVmTestSharedLoot.Box(502ul, 60.0);
    shared.VmTestPlace(gone, true, false);
    shared.VmTestPlace(here, true, false);
    TandemVmRemove(GameInstance.FindEntityByID(GetGameInstance(), gone));
    TandemVmEqualInt(shared.VmTestTrim(5.0), 2, "not yet");
    TandemVmEqualInt(shared.VmTestTrim(11.0), 1, "the one in our world");
  }
}
