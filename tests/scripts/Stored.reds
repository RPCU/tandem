// What a guest's V stores in the host's world (Stored.reds, VRecord.reds
// StoreMove): still its own in the record, and only that comes out again.

public class TandemVmTestStored {
  private static func Scene() -> ref<GameObject> {
    VmScene.Reset();
    TandemVmSetInt("hwOverlay", 1);
    TandemVmSet("system:EquipmentSystem", new VmEquipment());
    TandemVmSet("system:CraftingSystem", new CraftingSystem());
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let items = GameInstance.GetTransactionSystem(GetGameInstance());
    items.GiveItem(player, ItemID.CreateFromSeedWithOffset(t"Items.VmGun", 7u, 0), 1);
    items.GiveItem(player, ItemID.FromTDBID(t"Items.VmJunk"), 5);
    return player;
  }

  // The screen hands the item it lists.
  private static func Data(player: ref<GameObject>, id: ItemID) -> ref<gameItemData> {
    let all: array<wref<gameItemData>>;
    GameInstance.GetTransactionSystem(GetGameInstance()).GetItemList(player, all);
    for item in all {
      if ItemID.GetTDBID(item.GetID()) == ItemID.GetTDBID(id) {
        return item;
      }
    }
    return null;
  }

  // The screen's move, as Trade.reds asks and makes it, the item by the id it
  // has in the pack (an id made anew is another item). How many moved.
  private static func Move(record: ref<TandemVRecord>, player: ref<GameObject>, like: ItemID, amount: Int32, taking: Bool) -> Int32 {
    let items = GameInstance.GetTransactionSystem(GetGameInstance());
    let item = TandemVmTestStored.Data(player, like);
    let id = item.GetID();
    let held = items.GetItemQuantity(player, id);
    let may = record.StoreMove(item, amount, taking);
    if may > 0 && taking {
      items.GiveItem(player, id, may);
    } else if may > 0 {
      items.RemoveItem(player, id, may);
    }
    TandemVmEqualInt(items.GetItemQuantity(player, id), taking ? held + may : held - may, "the pack after the move");
    return may;
  }

  private static func Snap(record: ref<TandemVRecord>) -> String {
    TandemVmSetStr("snap", "");
    record.VmTestSnapshot(1);
    return TandemVmGetStr("snap");
  }

  // Stored, the gun and three junk are off our V and in its record all the
  // same, once, at every snapshot: a session that ends now brings them home.
  public static func TestStoredIsStillOurs() -> Void {
    let player = TandemVmTestStored.Scene();
    let record = new TandemVRecord();
    record.VmTestStart();
    let gun = ItemID.CreateFromSeedWithOffset(t"Items.VmGun", 7u, 0);
    let junk = ItemID.FromTDBID(t"Items.VmJunk");
    TandemVmEqualInt(TandemVmTestStored.Move(record, player, gun, 1, false), 1, "the gun goes in");
    TandemVmEqualInt(TandemVmTestStored.Move(record, player, junk, 3, false), 3, "three junk go in");
    let i = 0;
    while i < 2 {
      let snap = TandemVmTestStored.Snap(record);
      TandemVmAssert(StrContains(snap, "1 item Items.VmGun 7 x1; "), "the gun in the record");
      TandemVmAssert(StrContains(snap, "1 item Items.VmJunk 2 x2; ") && StrContains(snap, "1 item Items.VmJunk 2 x3; "), "the junk whole: two held, three stored");
      i += 1;
    }
  }

  // No more comes out than went in, in several moves of one stack too: the
  // storage's own things are our save's, and would be there twice.
  public static func TestOnlyOursComesOut() -> Void {
    let player = TandemVmTestStored.Scene();
    let record = new TandemVRecord();
    record.VmTestStart();
    let junk = ItemID.FromTDBID(t"Items.VmJunk");
    TandemVmEqualInt(TandemVmTestStored.Move(record, player, junk, 1, true), 0, "nothing of ours in there yet");
    TandemVmTestStored.Move(record, player, junk, 1, false);
    TandemVmTestStored.Move(record, player, junk, 2, false);
    TandemVmEqualInt(TandemVmTestStored.Move(record, player, junk, 9, true), 3, "nine asked, our three come out");
    TandemVmEqualInt(TandemVmTestStored.Move(record, player, junk, 1, true), 0, "and no more");
    let snap = TandemVmTestStored.Snap(record);
    TandemVmAssert(StrContains(snap, "1 item Items.VmJunk 2 x5; ") && !StrContains(snap, "Items.VmJunk 2 x3"), "all five on our V, counted once");
  }

  // The game makes a move a moment after it was asked: counted then, never
  // lost.
  public static func TestALateMoveIsCounted() -> Void {
    let player = TandemVmTestStored.Scene();
    let record = new TandemVRecord();
    record.VmTestStart();
    let items = GameInstance.GetTransactionSystem(GetGameInstance());
    let junk = ItemID.FromTDBID(t"Items.VmJunk");
    record.StoreMove(TandemVmTestStored.Data(player, junk), 3, false);
    record.StoreMoved(junk, null);
    items.RemoveItem(player, junk, 3);
    let snap = TandemVmTestStored.Snap(record);
    TandemVmAssert(StrContains(snap, "Items.VmJunk 2 x2; ") && StrContains(snap, "Items.VmJunk 2 x3; "), "two held, three stored");
    snap = TandemVmTestStored.Snap(record);
    TandemVmAssert(StrContains(snap, "Items.VmJunk 2 x3; "), "counted once");
  }

  // A copy of the stored gun (the partner's: one record and seed) comes into
  // the pack: each keeps a name of its own in the record, the stored one its
  // own (its state is kept under it).
  public static func TestTheStoredOneKeepsItsName() -> Void {
    let player = TandemVmTestStored.Scene();
    let record = new TandemVRecord();
    record.VmTestStart();
    TandemVmTestStored.Snap(record);
    let items = GameInstance.GetTransactionSystem(GetGameInstance());
    let gun = ItemID.CreateFromSeedWithOffset(t"Items.VmGun", 7u, 0);
    TandemVmTestStored.Move(record, player, gun, 1, false);
    items.GiveItem(player, gun, 1);
    let snap = TandemVmTestStored.Snap(record);
    TandemVmAssert(StrFindFirst(snap, "Items.VmGun 8 x1; ") > 0 && StrFindFirst(snap, "Items.VmGun 8 x1; ") < StrFindFirst(snap, "Items.VmGun 7 x1; "), "the one in the pack takes the next name, the stored one keeps its own: " + snap);
  }

  // Outside the host's world while the record is in force (the join's save,
  // the gains given at home): nothing moves.
  public static func TestShutWhileTheRecordSettles() -> Void {
    let player = TandemVmTestStored.Scene();
    let record = new TandemVRecord();
    record.VmTestStart();
    TandemVmSetInt("hwOverlay", 0);
    TandemVmEqualInt(TandemVmTestStored.Move(record, player, ItemID.FromTDBID(t"Items.VmJunk"), 1, false), 0, "shut");
  }

  // A move the game does not make is none: the item stays our V's, once.
  public static func TestAMoveNotMadeIsNone() -> Void {
    TandemVmTestStored.Scene();
    let record = new TandemVRecord();
    record.VmTestStart();
    let gun = ItemID.CreateFromSeedWithOffset(t"Items.VmGun", 7u, 0);
    TandemVmEqualInt(record.StoreMove(TandemVmTestStored.Data(GetPlayer(GetGameInstance()), gun), 1, false), 1, "asked");
    let snap = TandemVmTestStored.Snap(record);
    TandemVmEqualInt(StrFindFirst(snap, "Items.VmGun 7 x1"), StrFindLast(snap, "Items.VmGun 7 x1"), "one gun");
  }
}
