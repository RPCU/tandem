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

  public func GetItemInSlot(obj: ref<GameObject>, slotID: TweakDBID) -> ref<ItemObject> {
    return slotID == t"AttachmentSlots.WeaponLeft" ? this.vmLeft : this.vmRight;
  }

  public func IsSlotSpawningAnyItem(obj: ref<GameObject>, slotID: TweakDBID) -> Bool {
    return false;
  }

  public func RemoveItemFromSlot(obj: ref<GameObject>, slotID: TweakDBID, opt shouldDestroyEntity: Bool, opt keepWorldTransform: Bool, opt skipSendAnimEquipEvents: Bool) -> Bool {
    if slotID == t"AttachmentSlots.WeaponLeft" {
      this.vmLeft = null;
    } else {
      this.vmRight = null;
    }
    return true;
  }

  public func AddItemToSlot(obj: ref<GameObject>, slotID: TweakDBID, itemID: ItemID, opt highPriority: Bool, opt itemObject: wref<ItemObject>, opt plane: ERenderingPlane, opt keepWorldTransform: Bool, opt ignoreRestrictions: Bool, opt garmentAppearanceName: CName, opt appearanceItem: ItemID, opt dontCacheEquippedItem: Bool) -> Bool {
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
}

@addMethod(TandemNpcAnims)
public func VmArm(body: ref<ScriptedPuppet>, proxy: ref<TandemNpcAnimProxy>, want: TweakDBID) -> Void {
  proxy.anim.weapon = want;
  this.Arm(body, proxy);
}
