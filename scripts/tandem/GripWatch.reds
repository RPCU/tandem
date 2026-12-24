// (test) Whether another V's puppet holds its weapon in its hand (item 32:
// a partner's pistol 40 cm from its hand, seated in a car, 2026-12-23).
//
// On a game with `test = on`, ten times a second, for each other player's
// puppet with an item in AttachmentSlots.WeaponRight (WeaponLeft too,
// against the left hand): the item's root, where it hangs from its slot,
// against the puppet's hand slot (its slot component's RightHand, as
// Scenes.reds reads a scene prop's grip). Off: over 0.2 m from it for half
// a second; its line (`grip watch: player P's item off its right hand`)
// says the state and every position, and its end another. The item hangs
// at its WeaponRight slot, 0.08 m from the hand on foot; leaning out of a
// car that slot was 0.42 m from the hand, the item on it (a1930b's probe,
// item 32, 2026-12-23): the slot itself is no reference, only logged. A
// reading can lag a moving hand by a frame (0.09 to 0.16 m on a scene
// prop, soak-guest 2026-12-21): one reading over the limit is not off.
//
// A weapon's muzzle sits on the weapon's own animated bones, where its mesh
// is drawn: its root at the hand with the mesh moved off it (the weapon's
// own graph) passes the first measure. The second: a ranged weapon's muzzle
// over its reach from the hand for half a second (`grip watch: player P's
// muzzle off its right hand`; a Lexington 0.26 m on foot, 0.44 m leaning
// out of a car, item 32). Its reach is its own: a gun's muzzle is as far
// from its root as it is long (Lexington 0.18 m, Overture 0.28 m, always the
// same: 0.357 m from the hand is an Overture held right, 2026-12-24), so the
// shortest length read of that record, a hand's grip (0.1 m) and 5 cm; never
// more than its kind's most: 0.45 m for a handgun or a revolver, 1.3 m for a
// sniper or precision rifle, 1 m for any other. Slots that follow another pose than the
// drawn one move hand, slot, item and muzzle together: no script read sees
// that (a1930b, item 32).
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
  // the item's root off the hand, the muzzle off it
  public let item: ref<TandemGripRun>;
  public let muzzle: ref<TandemGripRun>;
}

// Over a limit since (-1: under it), said, the most over.
public class TandemGripRun {
  public let since: Float;
  public let said: Bool;
  public let most: Float;
}

public class TandemGripWatch {
  private let m_hands: array<ref<TandemGripHand>>;
  // Its own clock: world seconds since its first tick (TandemClock).
  private let m_origin: Double;
  private let m_started: Bool;
  private let m_next: Float;
  // The shortest muzzle-to-root length read of each weapon record.
  private let m_guns: array<TweakDBID>;
  private let m_lengths: array<Float>;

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
    hand.item = new TandemGripRun();
    hand.item.since = -1.0;
    hand.muzzle = new TandemGripRun();
    hand.muzzle.since = -1.0;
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
    this.Judge(seen, seen.item, n"item", now, fromHand, 0.2, raw);
    this.JudgeMuzzle(seen, now, item, handAt, raw);
  }

  // A ranged weapon's muzzle against the hand, within its reach.
  private func JudgeMuzzle(seen: ref<TandemGripHand>, now: Float, item: ref<ItemObject>, handAt: Vector4, raw: String) -> Void {
    let weapon = item as WeaponObject;
    let most = TandemGripWatch.Reach(item);
    if !IsDefined(weapon) || most <= 0.0 {
      return;
    }
    let muzzle = weapon.GetMuzzleSlotWorldTransform();
    let at = muzzle.position;
    let length = this.LengthOf(ItemID.GetTDBID(item.GetItemID()), Vector4.Distance(at, item.GetWorldPosition()));
    let reach = TandemGripWatch.Limit(length, most);
    this.Judge(seen, seen.muzzle, n"muzzle", now, Vector4.Distance(at, handAt), reach, raw);
  }

  // The weapon's own length: the shortest read of its record so far. (A
  // muzzle not placed yet reads at the root: under 5 cm is no gun's.)
  public func LengthOf(record: TweakDBID, length: Float) -> Float {
    let i = ArrayFindFirst(this.m_guns, record);
    if length < 0.05 {
      return i < 0 ? 0.0 : this.m_lengths[i];
    }
    if i < 0 {
      ArrayPush(this.m_guns, record);
      ArrayPush(this.m_lengths, length);
      return length;
    }
    this.m_lengths[i] = MinF(this.m_lengths[i], length);
    return this.m_lengths[i];
  }

  // How far its muzzle may be from the hand: its length, a grip, 5 cm;
  // `most` for its kind, and that alone while its length is not known.
  public static func Limit(length: Float, most: Float) -> Float {
    return length <= 0.0 ? most : MinF(length + 0.15, most);
  }

  // The most a ranged weapon's muzzle may be from the hand holding it, by
  // its kind; 0 for a weapon that is not ranged.
  private static func Reach(item: ref<ItemObject>) -> Float {
    let id = item.GetItemID();
    if !WeaponObject.IsRanged(id) {
      return 0.0;
    }
    let kind = RPGManager.GetItemType(id);
    if Equals(kind, gamedataItemType.Wea_Handgun) || Equals(kind, gamedataItemType.Wea_Revolver) {
      return 0.45;
    }
    if Equals(kind, gamedataItemType.Wea_SniperRifle) || Equals(kind, gamedataItemType.Wea_PrecisionRifle) {
      return 1.3;
    }
    return 1.0;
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

  // Over its limit for half a second: said once, and its end.
  private func Judge(seen: ref<TandemGripHand>, run: ref<TandemGripRun>, what: CName, now: Float, off: Float, limit: Float, raw: String) -> Void {
    if off <= limit {
      if run.said {
        TandemNative.Log(s"grip watch: player \(seen.player)'s \(NameToString(what)) back at its \(TandemGripWatch.Side(seen.left)) hand after \(now - run.since) s, \(run.most) m off at most");
      }
      TandemGripWatch.Clear(run);
      return;
    }
    if run.since < 0.0 {
      run.since = now;
    }
    run.most = MaxF(run.most, off);
    if !run.said && now - run.since >= 0.5 {
      run.said = true;
      TandemNative.Log(s"grip watch: player \(seen.player)'s \(NameToString(what)) off its \(TandemGripWatch.Side(seen.left)) hand: \(off) m (limit \(limit) m) for \(now - run.since) s (\(seen.state)); \(raw)");
    }
  }

  private static func Clear(run: ref<TandemGripRun>) -> Void {
    run.since = -1.0;
    run.said = false;
    run.most = 0.0;
  }

  // Nothing in that hand (or its hand not read): said once.
  private func Empty(seen: ref<TandemGripHand>) -> Void {
    if StrLen(seen.state) == 0 {
      return;
    }
    let after = seen.item.said || seen.muzzle.said ? s" (it was off, \(MaxF(seen.item.most, seen.muzzle.most)) m at most)" : "";
    TandemNative.Log(s"grip watch: player \(seen.player), \(TandemGripWatch.Side(seen.left)) hand: empty\(after)");
    seen.state = "";
    TandemGripWatch.Clear(seen.item);
    TandemGripWatch.Clear(seen.muzzle);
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
