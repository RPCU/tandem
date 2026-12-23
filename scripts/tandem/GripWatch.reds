// (test) Whether another V's puppet holds its weapon in its hand (item 32:
// a partner's pistol 40 cm from its hand, seated in a car, 2026-12-23).
//
// On a game with `test = on`, ten times a second, for each other player's
// puppet with an item in AttachmentSlots.WeaponRight (WeaponLeft too,
// against the left hand): the item's root, where it hangs from its slot,
// against the puppet's hand slot (its slot component's RightHand, as
// Scenes.reds reads a scene prop's grip) and against the slot component's
// WeaponRight when it has one. Off: over 0.1 m from both for half a second;
// its line (`grip watch: player P's item off its right hand`) says the
// state and every position, and its end another. A reading can lag a moving
// hand by a frame (0.09 to 0.16 m on a scene prop, soak-guest 2026-12-21):
// one reading over the limit is not off.
//
// Every position is logged at each change of state (on foot or crouched;
// seated in a car or on a bike, its seat and VehicleCombat mode; the item
// and its type; the hand emptied), and once a second at debug; with them,
// a weapon's muzzle (on the weapon's own bones, where its mesh is drawn).
public class TandemGripHand {
  public let player: Uint32;
  public let left: Bool;
  public let state: String;
  public let rawAt: Float;
  // over the limit since (-1: under it), said off, the most it was off
  public let overSince: Float;
  public let said: Bool;
  public let offMax: Float;
}

public class TandemGripWatch {
  private let m_hands: array<ref<TandemGripHand>>;
  // Its own clock: world seconds since its first tick (TandemClock).
  private let m_origin: Double;
  private let m_started: Bool;
  private let m_next: Float;

  public func Tick(game: GameInstance, exact: Double, puppets: array<ref<TandemPuppet>>) -> Void {
    if !this.m_started {
      this.m_origin = exact;
      this.m_started = true;
    }
    let now = TandemClock.Between(this.m_origin, exact);
    if now < this.m_next {
      return;
    }
    this.m_next = now + 0.1;
    for puppet in puppets {
      let body = GameInstance.GetDynamicEntitySystem().GetEntity(puppet.id) as ScriptedPuppet;
      if IsDefined(body) {
        this.Hand(game, now, puppet, body, false);
        this.Hand(game, now, puppet, body, true);
      }
    }
  }

  private func HandOf(player: Uint32, left: Bool) -> ref<TandemGripHand> {
    for hand in this.m_hands {
      if hand.player == player && Equals(hand.left, left) {
        return hand;
      }
    }
    let hand = new TandemGripHand();
    hand.player = player;
    hand.left = left;
    hand.overSince = -1.0;
    ArrayPush(this.m_hands, hand);
    return hand;
  }

  private func Hand(game: GameInstance, now: Float, puppet: ref<TandemPuppet>, body: ref<ScriptedPuppet>, left: Bool) -> Void {
    let seen = this.HandOf(puppet.player, left);
    let item = GameInstance.GetTransactionSystem(game).GetItemInSlot(body, left ? t"AttachmentSlots.WeaponLeft" : t"AttachmentSlots.WeaponRight");
    let slots = body.GetSlotComponent();
    let handAt = TandemGripWatch.SlotAt(slots, left ? n"LeftHand" : n"RightHand");
    if !IsDefined(item) || handAt.W == 0.0 {
      this.Empty(seen);
      return;
    }
    let slotAt = TandemGripWatch.SlotAt(slots, left ? n"WeaponLeft" : n"WeaponRight");
    let itemAt = item.GetWorldPosition();
    let fromHand = Vector4.Distance(itemAt, handAt);
    let fromSlot = slotAt.W > 0.0 ? Vector4.Distance(itemAt, slotAt) : -1.0;
    let slotText = slotAt.W > 0.0 ? s"at \(slotAt.X) \(slotAt.Y) \(slotAt.Z)" : "not read";
    let raw = s"its hand at \(handAt.X) \(handAt.Y) \(handAt.Z), its weapon slot \(slotText), the item at \(itemAt.X) \(itemAt.Y) \(itemAt.Z): \(fromHand) m from the hand, \(fromSlot) m from the slot\(TandemGripWatch.Muzzle(item, itemAt, handAt))";
    this.Say(seen, now, TandemGripWatch.StateOf(game, puppet, item), raw);
    this.Judge(seen, now, fromSlot >= 0.0 ? MinF(fromHand, fromSlot) : fromHand, raw);
  }

  // A weapon's muzzle, on its own animated bones (where its mesh is drawn):
  // against the item's root and the hand. Its root at the hand, its muzzle
  // much further than its barrel: the weapon's own graph moves its mesh
  // (a1930b's probe, `puppet hands`, reads the same).
  private static func Muzzle(item: ref<ItemObject>, itemAt: Vector4, handAt: Vector4) -> String {
    let weapon = item as WeaponObject;
    if !IsDefined(weapon) {
      return "";
    }
    let muzzle = weapon.GetMuzzleSlotWorldTransform();
    let at = muzzle.position;
    return s"; its muzzle at \(at.X) \(at.Y) \(at.Z): \(Vector4.Distance(at, itemAt)) m from the item, \(Vector4.Distance(at, handAt)) m from the hand";
  }

  // A slot's world position (W 1), or none read (W 0).
  private static func SlotAt(slots: ref<SlotComponent>, name: CName) -> Vector4 {
    let at = WorldTransform();
    if !IsDefined(slots) || !slots.GetSlotTransform(name, at) {
      return Vector4(0.0, 0.0, 0.0, 0.0);
    }
    let p = WorldPosition.ToVector4(WorldTransform.GetWorldPosition(at));
    return Vector4(p.X, p.Y, p.Z, 1.0);
  }

  // Every position at a change of state, and once a second at debug.
  private func Say(seen: ref<TandemGripHand>, now: Float, state: String, raw: String) -> Void {
    if NotEquals(state, seen.state) {
      TandemNative.Log(s"grip watch: player \(seen.player), \(TandemGripWatch.Side(seen.left)) hand: \(state); \(raw)");
      seen.state = state;
      seen.rawAt = now;
    } else if now - seen.rawAt >= 1.0 {
      TandemNative.LogDebug(s"grip watch: player \(seen.player), \(TandemGripWatch.Side(seen.left)) hand: \(state); \(raw)");
      seen.rawAt = now;
    }
  }

  // Off over 0.1 m for half a second: said once, and its end.
  private func Judge(seen: ref<TandemGripHand>, now: Float, off: Float, raw: String) -> Void {
    if off <= 0.1 {
      if seen.said {
        TandemNative.Log(s"grip watch: player \(seen.player)'s item back in its \(TandemGripWatch.Side(seen.left)) hand after \(now - seen.overSince) s, \(seen.offMax) m off at most");
      }
      seen.overSince = -1.0;
      seen.said = false;
      seen.offMax = 0.0;
      return;
    }
    if seen.overSince < 0.0 {
      seen.overSince = now;
    }
    seen.offMax = MaxF(seen.offMax, off);
    if !seen.said && now - seen.overSince >= 0.5 {
      seen.said = true;
      TandemNative.Log(s"grip watch: player \(seen.player)'s item off its \(TandemGripWatch.Side(seen.left)) hand: \(off) m for \(now - seen.overSince) s (\(seen.state)); \(raw)");
    }
  }

  // Nothing in that hand (or its hand not read): said once.
  private func Empty(seen: ref<TandemGripHand>) -> Void {
    if StrLen(seen.state) == 0 {
      return;
    }
    let after = seen.said ? s" (it was off, \(seen.offMax) m at most)" : "";
    TandemNative.Log(s"grip watch: player \(seen.player), \(TandemGripWatch.Side(seen.left)) hand: empty\(after)");
    seen.state = "";
    seen.overSince = -1.0;
    seen.said = false;
    seen.offMax = 0.0;
  }

  private static func Side(left: Bool) -> String {
    return left ? "left" : "right";
  }

  // On foot or crouched; seated in a car or on a bike (its seat, its
  // VehicleCombat mode); the item and its type.
  private static func StateOf(game: GameInstance, puppet: ref<TandemPuppet>, item: ref<ItemObject>) -> String {
    let id = item.GetItemID();
    let kind = RPGManager.GetItemType(id);
    let what = s"holds \(TandemNames.Of(ItemID.GetTDBID(id))) (\(EnumValueToString("gamedataItemType", Cast<Int64>(EnumInt(kind)))))";
    if EntityID.IsDefined(puppet.seatedIn) {
      let car = GameInstance.FindEntityByID(game, puppet.seatedIn);
      let ride = IsDefined(car as BikeObject) ? "on a bike" : "in a car";
      return s"\(ride), \(NameToString(puppet.seatedSlot)), mode \(TandemWheels.SeatCombatOf(puppet.player)), \(what)";
    }
    let stance = TandemNative.RemoteStance(puppet.player);
    let crouched = stance == 1 || stance == 11 || stance == 12;
    return s"\(crouched ? "crouched" : "on foot"), \(what)";
  }
}
