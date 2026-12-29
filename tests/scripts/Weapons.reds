// The guns a body of ours is given at each change (scripts/tandem/
// Weapons.reds Hold, Shed): what its hands put away does not pile up in its
// inventory, on a player's puppet nor on an NPC's proxy, and a proxy keeps
// one of each gun for the day our game runs that NPC.

public abstract class VmStubsWeapons {
  public static func TandemStory_SceneHolds(npc: Uint32, player: Uint32) -> Bool {
    return false;
  }
}

// The two hands of one body; its inventory is the VM's.
public class VmHands extends TransactionSystem {
  public let vmRight: ref<ItemObject>;
  public let vmLeft: ref<ItemObject>;
  // The preview copies made so far: each another item, as in the game, where
  // each is made from a garment of its own (research loot.md §13.482).
  public let vmPreviews: Uint32;
  public let vmPutIn: Int32;
  public let vmTakenOut: Int32;

  public func CreatePreviewItemID(itemID: ItemID) -> ItemID {
    return ItemID.CreateFromSeedWithOffset(ItemID.GetTDBID(itemID), 9000u + this.vmPreviews, 0);
  }

  public func GivePreviewItemByItemID(obj: ref<GameObject>, itemID: ItemID) -> Bool {
    this.vmPreviews += 1u;
    return this.GiveItem(obj, this.CreatePreviewItemID(itemID), 1);
  }

  public func GetItemInSlot(obj: ref<GameObject>, slotID: TweakDBID) -> ref<ItemObject> {
    return slotID == t"AttachmentSlots.WeaponLeft" ? this.vmLeft : this.vmRight;
  }

  public func IsSlotSpawningAnyItem(obj: ref<GameObject>, slotID: TweakDBID) -> Bool {
    return false;
  }

  public func RemoveItemFromSlot(obj: ref<GameObject>, slotID: TweakDBID, opt shouldDestroyEntity: Bool, opt keepWorldTransform: Bool, opt skipSendAnimEquipEvents: Bool) -> Bool {
    this.vmTakenOut += 1;
    if slotID == t"AttachmentSlots.WeaponLeft" {
      this.vmLeft = null;
    } else {
      this.vmRight = null;
    }
    return true;
  }

  public func AddItemToSlot(obj: ref<GameObject>, slotID: TweakDBID, itemID: ItemID, opt highPriority: Bool, opt itemObject: wref<ItemObject>, opt plane: ERenderingPlane, opt keepWorldTransform: Bool, opt ignoreRestrictions: Bool, opt garmentAppearanceName: CName, opt appearanceItem: ItemID, opt dontCacheEquippedItem: Bool) -> Bool {
    this.vmPutIn += 1;
    let object = new WeaponObject();
    TandemVmSetNative(object, "item", ToVariant(itemID));
    if slotID == t"AttachmentSlots.WeaponLeft" {
      this.vmLeft = object;
    } else {
      this.vmRight = object;
    }
    return true;
  }
}

public class VmSlotRecord extends AttachmentSlot_Record {
  public let vmId: TweakDBID;

  public func GetID() -> TweakDBID {
    return this.vmId;
  }
}

public class VmGarmentRecord extends Item_Record {
  public let vmSlot: ref<VmSlotRecord>;

  public static func Make(id: TweakDBID, slot: TweakDBID) -> Void {
    let record = new VmGarmentRecord();
    record.vmSlot = new VmSlotRecord();
    record.vmSlot.vmId = slot;
    TandemVmSet("record:" + TDBID.ToStringDEBUG(id), record);
  }

  public func PlacementSlots(out outList: array<wref<AttachmentSlot_Record>>) -> Void {
    ArrayPush(outList, this.vmSlot);
  }
}

public class TandemVmTestWeapons {
  private static func Begin() -> ref<VmNpc> {
    VmScene.Reset();
    TandemVmSet("GetTransactionSystem", new VmHands());
    return VmScene.Npc(9301ul, t"Character.Test", new Vector4(0.0, 0.0, 0.0, 1.0));
  }

  // A partner that swaps two guns a hundred times (System.reds Rearm).
  public static func TestAPuppetKeepsTwoGuns() -> Void {
    let body = TandemVmTestWeapons.Begin();
    let away: array<ItemID>;
    let i = 0;
    while i < 100 {
      let want = i % 2 == 0 ? t"Items.VmOne" : t"Items.VmTwo";
      away = TandemWeapons.Shed(body, away, want, TDBID.None());
      TandemWeapons.Hold(body, t"AttachmentSlots.WeaponRight", want);
      i += 1;
    }
    TandemVmEqualInt(TandemWeapons.CountOf(body, t"Items.VmOne") + TandemWeapons.CountOf(body, t"Items.VmTwo"), 2, "the one held, the one just put away");
  }

  // An NPC another game runs, the same: two of each gun at most, and never
  // none, its own among them (our game may run it next).
  public static func TestAProxyKeepsOneOfEachGun() -> Void {
    let body = TandemVmTestWeapons.Begin();
    let anims = new TandemNpcAnims();
    let proxy = new TandemNpcAnimProxy();
    // Its own gun in its hand as it comes.
    TandemWeapons.Hold(body, t"AttachmentSlots.WeaponRight", t"Items.VmOne");
    let i = 0;
    while i < 100 {
      anims.VmArm(body, proxy, i % 2 == 0 ? t"Items.VmTwo" : t"Items.VmOne");
      let one = TandemWeapons.CountOf(body, t"Items.VmOne");
      let two = TandemWeapons.CountOf(body, t"Items.VmTwo");
      TandemVmAssert(one >= 1 && one <= 2 && two >= 1 && two <= 2, s"change \(i): one or two of each (\(one), \(two))");
      i += 1;
    }
    // Drawn and put away a hundred times.
    i = 0;
    while i < 100 {
      anims.VmArm(body, proxy, i % 2 == 0 ? TDBID.None() : t"Items.VmOne");
      let one = TandemWeapons.CountOf(body, t"Items.VmOne");
      TandemVmAssert(one >= 1 && one <= 2, s"draw \(i): one or two (\(one))");
      i += 1;
    }
    TandemVmAssert(TandemWeapons.CountOf(body, t"Items.VmTwo") >= 1, "the other gun is still there");
  }

  private static func Unique(record: TweakDBID, seed: Uint32) -> ItemID {
    return ItemID.CreateFromSeedWithOffset(record, seed, 0);
  }

  // A unique item is found by its record and named by its own id.
  public static func TestAnItemIsFoundByItsRecord() -> Void {
    let body = TandemVmTestWeapons.Begin();
    let items = GameInstance.GetTransactionSystem(body.GetGame());
    let round = TandemVmTestWeapons.Unique(t"Items.VmRound", 7u);
    TandemVmAssert(!ItemID.IsValid(TandemWeapons.ItemOf(body, t"Items.VmRound")), "none yet");
    items.GiveItem(body, round, 1);
    TandemVmAssert(!items.HasItem(body, ItemID.FromTDBID(t"Items.VmRound")), "an id made again finds none");
    TandemVmAssert(TandemWeapons.ItemOf(body, t"Items.VmRound") == round, "its own id");
    TandemVmAssert(!ItemID.IsValid(TandemWeapons.ItemOf(body, t"Items.VmRound", true)), "no preview copy");
  }

  // One garment changed: the others are neither taken off nor put on.
  public static func TestWhatStaysOnIsLeftOn() -> Void {
    let body = TandemVmTestWeapons.Begin();
    let hands = GameInstance.GetTransactionSystem(body.GetGame()) as VmHands;
    TandemOutfit.Change(body, [], [t"Items.VmShirt", t"Items.VmCoat"]);
    TandemVmEqualInt(hands.vmPutIn, 2, "dressed");
    TandemOutfit.Change(body, [t"Items.VmShirt", t"Items.VmCoat"], [t"Items.VmShirt", t"Items.VmHat"]);
    TandemVmEqualInt(hands.vmTakenOut, 1, "the coat off alone");
    TandemVmEqualInt(hands.vmPutIn, 3, "the hat on alone");
  }

  // Another coat: the glasses stay on, and are counted with what it wears
  // (partner-woman, 2026-12-24: on her face, and missing from the answer).
  public static func TestGlassesStayOnUnderAnotherCoat() -> Void {
    let body = TandemVmTestWeapons.Begin();
    let hands = GameInstance.GetTransactionSystem(body.GetGame()) as VmHands;
    VmGarmentRecord.Make(t"Items.VmGlasses", t"AttachmentSlots.Eyes");
    VmGarmentRecord.Make(t"Items.VmVest", t"AttachmentSlots.Torso");
    VmGarmentRecord.Make(t"Items.VmCape", t"AttachmentSlots.Torso");
    TandemOutfit.Change(body, [], [t"Items.VmGlasses", t"Items.VmVest"]);
    TandemOutfit.Change(body, [t"Items.VmGlasses", t"Items.VmVest"], [t"Items.VmGlasses", t"Items.VmCape"]);
    TandemVmEqualInt(hands.vmTakenOut, 1, "the vest off alone");
    TandemVmEqualInt(hands.vmPutIn, 3, "the cape on alone");
    let shown = false;
    for slot in TandemOutfit.Slots() {
      shown = shown || slot == TandemOutfit.SlotOf(t"Items.VmGlasses");
    }
    TandemVmAssert(shown, "the glasses' slot is one of its clothes'");
  }

  // A chosen breast size shows on a bare chest alone: a big one came through
  // a shirt and a jacket (2026-12-24).
  public static func TestAGarmentCoversTheChest() -> Void {
    TandemVmTestWeapons.Begin();
    VmGarmentRecord.Make(t"Items.VmGlasses", t"AttachmentSlots.Eyes");
    VmGarmentRecord.Make(t"Items.VmTrousers", t"AttachmentSlots.Legs");
    VmGarmentRecord.Make(t"Items.VmVest", t"AttachmentSlots.Torso");
    VmGarmentRecord.Make(t"Items.VmTee", t"AttachmentSlots.Chest");
    VmGarmentRecord.Make(t"Items.VmSuit", t"AttachmentSlots.Outfit");
    TandemVmAssert(!TandemOutfit.ChestCovered([]), "nothing on");
    TandemVmAssert(!TandemOutfit.ChestCovered([t"Items.VmGlasses", t"Items.VmTrousers"]), "a bare chest");
    TandemVmAssert(TandemOutfit.ChestCovered([t"Items.VmTrousers", t"Items.VmTee"]), "a shirt");
    TandemVmAssert(TandemOutfit.ChestCovered([t"Items.VmVest"]), "a coat alone");
    TandemVmAssert(TandemOutfit.ChestCovered([t"Items.VmSuit"]), "an outfit");
  }

  // Two garments of one slot (a clothing mod's): the slot is emptied for the
  // one that goes, so the one that stays is put on again.
  public static func TestOneThatSharesASlotIsPutOnAgain() -> Void {
    let body = TandemVmTestWeapons.Begin();
    let hands = GameInstance.GetTransactionSystem(body.GetGame()) as VmHands;
    VmGarmentRecord.Make(t"Items.VmVest", t"AttachmentSlots.Torso");
    VmGarmentRecord.Make(t"Items.VmCape", t"AttachmentSlots.Torso");
    VmGarmentRecord.Make(t"Items.VmBoots", t"AttachmentSlots.Feet");
    TandemOutfit.Change(body, [], [t"Items.VmVest", t"Items.VmCape", t"Items.VmBoots"]);
    TandemOutfit.Change(body, [t"Items.VmVest", t"Items.VmCape", t"Items.VmBoots"], [t"Items.VmVest", t"Items.VmBoots"]);
    TandemVmEqualInt(hands.vmTakenOut, 1, "the cape off");
    TandemVmEqualInt(hands.vmPutIn, 4, "the vest on again, the boots left");
    TandemVmEqualInt(TandemWeapons.CountOf(body, t"Items.VmVest"), 1, "the same vest");
  }

  // Its player changes clothes and back: one copy of each garment for good.
  public static func TestAGarmentIsGivenOnce() -> Void {
    let body = TandemVmTestWeapons.Begin();
    let i = 0;
    while i < 10 {
      TandemOutfit.WearPreview(body, [t"Items.VmShirt"]);
      TandemOutfit.WearPreview(body, [t"Items.VmCoat"]);
      i += 1;
    }
    TandemVmEqualInt(TandemWeapons.CountOf(body, t"Items.VmShirt"), 1, "one shirt");
    TandemVmEqualInt(TandemWeapons.CountOf(body, t"Items.VmCoat"), 1, "one coat");
  }

  // What a scene put in a hand leaves the body's inventory a second after it
  // left the hand; an NPC's proxy keeps the last of its record.
  public static func TestAScenesGunIsTakenBack() -> Void {
    for npc in [false, true] {
      for own in [false, true] {
        let body = TandemVmTestWeapons.Begin();
        let items = GameInstance.GetTransactionSystem(body.GetGame());
        let gun = TandemVmTestWeapons.Unique(t"Items.VmOne", 7u);
        if own {
          items.GiveItem(body, TandemVmTestWeapons.Unique(t"Items.VmOne", 5u), 1);
        }
        items.GiveItem(body, gun, 1);
        items.AddItemToSlot(body, t"AttachmentSlots.WeaponRight", gun);
        let scenes = new TandemScenes();
        scenes.VmPutDown(body, t"Items.VmOne", npc);
        TandemVmAssert(items.HasItem(body, gun), "still there as it leaves the hand");
        scenes.VmDrop(10.0);
        scenes.VmDrop(10.5);
        TandemVmAssert(items.HasItem(body, gun), "and half a second on");
        scenes.VmDrop(11.1);
        let left = TandemWeapons.CountOf(body, t"Items.VmOne");
        TandemVmEqualInt(left, own || npc ? 1 : 0, s"an NPC \(npc), one of its own \(own)");
      }
    }
  }

  // An NPC's thrown knife leaves its proxy; its own knife stays.
  public static func TestAThrownKnifeIsTakenBack() -> Void {
    let body = TandemVmTestWeapons.Begin();
    let items = GameInstance.GetTransactionSystem(body.GetGame());
    let own = TandemVmTestWeapons.Unique(t"Items.VmKnife", 5u);
    let thrown = TandemVmTestWeapons.Unique(t"Items.VmKnife", 7u);
    items.GiveItem(body, own, 1);
    items.GiveItem(body, thrown, 1);
    let throws = new TandemThrows();
    throws.VmSpent(body, t"Items.VmKnife", thrown);
    TandemVmAssert(!items.HasItem(body, thrown) && items.HasItem(body, own), "the thrown one gone, its own there");
  }
}

@addMethod(TandemScenes)
public func VmPutDown(body: ref<GameObject>, record: TweakDBID, npc: Bool) -> Void {
  this.m_game = body.GetGame();
  let held = new TandemSceneHeld();
  held.record = record;
  held.npc = npc ? 9u : 0u;
  held.placed = true;
  held.on = body.GetEntityID();
  this.Unplace(held);
}

@addMethod(TandemScenes)
public func VmDrop(now: Float) -> Void {
  this.DropPutDown(now);
}

@addMethod(TandemThrows)
public func VmSpent(body: ref<GameObject>, record: TweakDBID, id: ItemID) -> Void {
  this.m_game = body.GetGame();
  let spent = new TandemSpentGrenade();
  spent.thrower = body.GetEntityID();
  spent.item = record;
  spent.id = id;
  this.PutAwayGrenades(spent);
}

@addMethod(TandemNpcAnims)
public func VmArm(body: ref<ScriptedPuppet>, proxy: ref<TandemNpcAnimProxy>, want: TweakDBID) -> Void {
  proxy.anim.weapon = want;
  this.Arm(body, proxy);
}
