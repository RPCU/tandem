// What comes into our V's inventory in a session (Loot.reds TakeAdded): the
// important items every player gets, and those that were our V's all along
// (a club's weapons check, the stash, a bag of our own).

public class VmLootQueue {
  public let queued: array<TandemQueuedObject>;

  public static func Get() -> ref<VmLootQueue> {
    let queue = TandemVmGet("loot queue") as VmLootQueue;
    if !IsDefined(queue) {
      queue = new VmLootQueue();
      TandemVmSet("loot queue", queue);
    }
    return queue;
  }
}

public abstract class VmStubsLoot {
  public static func TandemStreaming_QueueObject(kind: Int32, object: ref<IScriptable>, a: Float, b: Float) -> Void {
    if kind != TandemObjectKind.ItemAdded() {
      return;
    }
    let one: TandemQueuedObject;
    one.object = object;
    one.a = a;
    one.b = b;
    ArrayPush(VmLootQueue.Get().queued, one);
  }

  public static func TandemStreaming_TakeObjects(kind: Int32) -> array<TandemQueuedObject> {
    let none: array<TandemQueuedObject>;
    if kind != TandemObjectKind.ItemAdded() {
      return none;
    }
    let queue = VmLootQueue.Get();
    let taken = queue.queued;
    queue.queued = none;
    return taken;
  }

  public static func TandemNative_SendSharedItem(kind: Int32, id: Uint32, record: TweakDBID, seed: Uint32, quantity: Int32) -> Void {
    TandemVmSetInt("items shared", TandemVmGetInt("items shared") + 1);
  }
}

@addMethod(TandemLoot)
public func VmTestAdded() -> Void {
  this.m_you = 2u;
  this.TakeAdded(2u);
}

@addMethod(TandemLoot)
public func VmTestPartnerLooted(record: TweakDBID, seed: Uint32) -> Void {
  let event: TandemLootEvent;
  event.player = 1u;
  event.record = record;
  event.seed = seed;
  event.quantity = 1;
  this.SharedLooted(event);
}

public class VmOneItem extends VmItemData {
  public func GetQuantity() -> Int32 {
    return 1;
  }
}

@addMethod(TandemStorySystem)
public func VmTestGuest(apart: Bool) -> Void {
  this.m_you = 2u;
  this.m_isHost = false;
  this.m_apart = apart;
}

public class TandemVmTestLoot {
  private static func Begin() -> ref<TandemLoot> {
    VmScene.Reset();
    TandemVmSet("loot queue", null);
    TandemVmSet("system:TandemStorySystem", null);
    TandemVmSetInt("you", 2);
    TandemVmSetInt("items shared", 0);
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    return new TandemLoot();
  }

  private static func Iconic(seed: Uint32) -> ref<VmItemData> {
    let data = new VmItemData();
    data.vmId = ItemID.CreateFromSeedWithOffset(t"Items.VmGun", seed, 0);
    data.vmType = gamedataItemType.Wea_Handgun;
    data.vmIconic = 1.0;
    let typed = new VmItemType();
    typed.vmType = data.vmType;
    let item = new VmItemRecord();
    item.vmType = typed;
    TandemVmSet("record:Items.VmGun", item);
    return data;
  }

  // In our V's pack, as the engine puts it there and tells it.
  private static func Comes(item: ref<VmItemData>) -> Void {
    let player = GetPlayer(GetGameInstance());
    GameInstance.GetTransactionSystem(GetGameInstance()).GiveItem(player, item.vmId, 1);
    TandemLoot.Added(player, item.vmId, item);
  }

  private static func Goes(item: ref<VmItemData>) -> Void {
    GameInstance.GetTransactionSystem(GetGameInstance()).RemoveItem(GetPlayer(GetGameInstance()), item.vmId, 1);
  }

  private static func Has(item: ref<VmItemData>) -> Bool {
    return GameInstance.GetTransactionSystem(GetGameInstance()).HasItem(GetPlayer(GetGameInstance()), item.vmId);
  }

  // Looted: every player gets it, once.
  public static func TestANewOneIsShared() -> Void {
    let loot = TandemVmTestLoot.Begin();
    loot.VmTestAdded();
    TandemVmTestLoot.Comes(TandemVmTestLoot.Iconic(11u));
    loot.VmTestAdded();
    TandemVmEqualInt(TandemVmGetInt("items shared"), 1, "looted: shared");
  }

  // Handed over and given back (a weapons check): no news to anybody. Before,
  // each iconic of our V went to every player (hostworld-locker 2026-12-25:
  // thirteen, from one locker).
  public static func TestBackFromALocker() -> Void {
    let loot = TandemVmTestLoot.Begin();
    let gun = TandemVmTestLoot.Iconic(11u);
    GameInstance.GetTransactionSystem(GetGameInstance()).GiveItem(GetPlayer(GetGameInstance()), gun.vmId, 1);
    loot.VmTestAdded();
    TandemVmTestLoot.Goes(gun);
    loot.VmTestAdded();
    TandemLoot.Back(gun);
    TandemVmTestLoot.Comes(gun);
    loot.VmTestAdded();
    TandemVmEqualInt(TandemVmGetInt("items shared"), 0, "our V's own, back");
    TandemVmAssert(TandemVmTestLoot.Has(gun), "and ours");
  }

  // A partner loots the same iconic while ours is in the locker: ours is
  // still ours when it comes back (it was deleted as a second copy).
  public static func TestOursKeptBesideAGift() -> Void {
    let loot = TandemVmTestLoot.Begin();
    let gun = TandemVmTestLoot.Iconic(11u);
    GameInstance.GetTransactionSystem(GetGameInstance()).GiveItem(GetPlayer(GetGameInstance()), gun.vmId, 1);
    loot.VmTestAdded();
    TandemVmTestLoot.Goes(gun);
    loot.VmTestPartnerLooted(t"Items.VmGun", 12u);
    TandemLoot.Added(GetPlayer(GetGameInstance()), TandemVmTestLoot.Iconic(12u).vmId, TandemVmTestLoot.Iconic(12u));
    loot.VmTestAdded();
    TandemLoot.Back(gun);
    TandemVmTestLoot.Comes(gun);
    loot.VmTestAdded();
    TandemVmAssert(TandemVmTestLoot.Has(gun) && !StrContains(TandemVmGetStr("logAll"), "taken out"), "our own gun stays");
    TandemVmEqualInt(TandemVmGetInt("items shared"), 0, "and is no news");
  }

  // Taken off our V and given back by the game itself (a quest), or dropped
  // and picked up again: told once, as it was looted.
  public static func TestToldOnce() -> Void {
    let loot = TandemVmTestLoot.Begin();
    let gun = TandemVmTestLoot.Iconic(11u);
    loot.VmTestAdded();
    TandemVmTestLoot.Comes(gun);
    loot.VmTestAdded();
    TandemVmTestLoot.Goes(gun);
    TandemVmTestLoot.Comes(gun);
    loot.VmTestAdded();
    TandemVmEqualInt(TandemVmGetInt("items shared"), 1, "the first time alone");
    TandemVmTestLoot.Comes(TandemVmTestLoot.Iconic(13u));
    loot.VmTestAdded();
    TandemVmEqualInt(TandemVmGetInt("items shared"), 2, "another of its kind is news");
  }

  // A second copy of a partner's gift is still taken out.
  public static func TestASecondCopyGoes() -> Void {
    let loot = TandemVmTestLoot.Begin();
    loot.VmTestAdded();
    let gift = TandemVmTestLoot.Iconic(12u);
    loot.VmTestPartnerLooted(t"Items.VmGun", 12u);
    TandemLoot.Added(GetPlayer(GetGameInstance()), gift.vmId, gift);
    loot.VmTestAdded();
    TandemVmTestLoot.Comes(TandemVmTestLoot.Iconic(14u));
    loot.VmTestAdded();
    TandemVmAssert(StrContains(TandemVmGetStr("logAll"), "the second copy taken out"), "the corpse's own copy");
    TandemVmEqualInt(TandemVmGetInt("items shared"), 0, "nothing told");
  }

  // A quest's prop, of the one id its record has.
  private static func Prop() -> ref<VmItemData> {
    let data = new VmOneItem();
    data.vmId = ItemID.FromTDBID(t"Items.VmChip");
    data.vmType = gamedataItemType.Gen_Misc;
    ArrayPush(data.vmTags, n"Quest");
    let typed = new VmItemType();
    typed.vmType = data.vmType;
    let item = new VmItemRecord();
    item.vmType = typed;
    TandemVmSet("record:Items.VmChip", item);
    return data;
  }

  private static func Story(apart: Bool) -> ref<TandemStorySystem> {
    let story = new TandemStorySystem();
    story.VmTestGuest(apart);
    TandemVmSet("system:TandemStorySystem", story);
    return story;
  }

  // The host's quest item given to a guest far away, its own world leading
  // there: the session's all the same, out again at the leave. Kept, it was
  // the guest's for good, and its own story's quests test the pack for it.
  public static func TestTheHostsPropGivenApart() -> Void {
    let loot = TandemVmTestLoot.Begin();
    let story = TandemVmTestLoot.Story(true);
    let chip = TandemVmTestLoot.Prop();
    loot.VmTestAdded();
    loot.VmTestPartnerLooted(t"Items.VmChip", 0u);
    TandemLoot.Added(GetPlayer(GetGameInstance()), chip.vmId, chip);
    loot.VmTestAdded();
    TandemVmEqualInt(story.SessionItemsLeft(), 1, "noted: taken back out at the leave");
    TandemVmEqualInt(TandemVmGetInt("items shared"), 0, "and no news");
  }

  // Our own gig's prop, apart: our quest's alone, nobody else's.
  public static func TestOurOwnGigsProp() -> Void {
    let loot = TandemVmTestLoot.Begin();
    let story = TandemVmTestLoot.Story(true);
    loot.VmTestAdded();
    TandemVmTestLoot.Comes(TandemVmTestLoot.Prop());
    loot.VmTestAdded();
    TandemVmEqualInt(TandemVmGetInt("items shared"), 0, "not the host's quest's");
    TandemVmEqualInt(story.SessionItemsLeft(), 0, "ours to keep");
  }

  // Beside the host: its quest's, for every player, ours until we leave.
  public static func TestAPropLootedTogether() -> Void {
    let loot = TandemVmTestLoot.Begin();
    let story = TandemVmTestLoot.Story(false);
    loot.VmTestAdded();
    TandemVmTestLoot.Comes(TandemVmTestLoot.Prop());
    loot.VmTestAdded();
    TandemVmEqualInt(TandemVmGetInt("items shared"), 1, "every player gets it");
    TandemVmEqualInt(story.SessionItemsLeft(), 1, "the session's");
  }
}
