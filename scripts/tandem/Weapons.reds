// Weapons between players: what each V holds (TandemNative.SendHeld from
// TandemSystem), and each shot, reload and melee swing, drawn on the puppet
// as the weapon's own effects and sounds, with no projectile or hit.
//
// Dual wielding (patch 2.4; docs/architecture/players.md, "Dual
// wielding"): the game runs one weapon state machine per held weapon, its
// owner that weapon (`WeaponRight`, `WeaponLeft`), so every wrap below runs
// once per hand and says which (IsLeftWeaponLogic): the shot, its bullet,
// its smart round and its reload are the hand's own on the others' games.

// Every shot of the local V's weapons passes here (the weapon state
// machine's shoot state, entered once per shot; burst and full auto
// re-enter it): docs/research/coop-player-vehicles.md §3.4.
@wrapMethod(ShootEvents)
protected final func OnEnter(stateContext: ref<StateContext>, scriptInterface: ref<StateGameScriptInterface>) -> Void {
  wrappedMethod(stateContext, scriptInterface);
  if (TandemNative.IsStarted() || TandemNative.Recording()) && IsDefined(scriptInterface.executionOwner as PlayerPuppet) {
    let weapon = this.GetWeaponObject(scriptInterface);
    if IsDefined(weapon) {
      let left = this.IsLeftWeaponLogic();
      // gamedataFxAction: Shoot 16, SilencedShoot 17
      TandemNative.SendShot(left, weapon.IsSilenced() ? 17 : 16);
      if left {
        TandemNative.LogDebug(s"weapons: our left hand's shot (\(TandemNames.Of(ItemID.GetTDBID(weapon.GetItemID()))))");
      }
      // A smart weapon's round homes on its lock on the others' games too
      // (Throws.reds); in a session only.
      let guided = false;
      let throws = TandemThrows.Of(scriptInterface.executionOwner.GetGame());
      if IsDefined(throws) && Equals(RPGManager.GetWeaponEvolution(weapon.GetItemID()), gamedataWeaponEvolution.Smart) {
        guided = throws.OnOurSmartShot(weapon, left);
      }
      // Any other shot, and a smart round with no lock the others know:
      // where it ended, for the others to draw the bullet (Presence.reds).
      if !guided {
        TandemPresenceSync.ShotFired(scriptInterface.executionOwner, weapon, left);
      }
    }
  }
}

// Reloads: the weapon's reload effects on the puppet (the hands are the pose
// stream's). EnterReload 5 when it starts, ExitReload 11 when it ends or
// is interrupted. Each hand's weapon reloads in its own state machine.
@wrapMethod(ReloadEvents)
protected final func OnEnter(stateContext: ref<StateContext>, scriptInterface: ref<StateGameScriptInterface>) -> Void {
  wrappedMethod(stateContext, scriptInterface);
  if (TandemNative.IsStarted() || TandemNative.Recording()) && IsDefined(scriptInterface.executionOwner as PlayerPuppet) {
    TandemNative.SendShot(this.IsLeftWeaponLogic(), 5);
  }
}

@wrapMethod(ReloadEvents)
protected func OnExit(stateContext: ref<StateContext>, scriptInterface: ref<StateGameScriptInterface>) -> Void {
  wrappedMethod(stateContext, scriptInterface);
  if (TandemNative.IsStarted() || TandemNative.Recording()) && IsDefined(scriptInterface.executionOwner as PlayerPuppet) {
    TandemNative.SendShot(this.IsLeftWeaponLogic(), 11);
  }
}

// Melee swings: every attack state (combo, strong, final, sprint, jump...)
// calls this base. On the puppet the weapon's own attack sound, as NPCs
// play it (tandem's effect 200: not a gamedataFxAction).
@wrapMethod(MeleeAttackGenericEvents)
public func OnEnter(stateContext: ref<StateContext>, scriptInterface: ref<StateGameScriptInterface>) -> Void {
  wrappedMethod(stateContext, scriptInterface);
  if (TandemNative.IsStarted() || TandemNative.Recording()) && IsDefined(scriptInterface.executionOwner as PlayerPuppet) {
    TandemNative.SendShot(false, 200);
  }
}

// (probe) Our V's strong melee in a session: what the game spawned for it
// and where the proxy it aims at stands. The gorilla arms' charged blows
// never reach a proxy's hit pipeline, from 0.7 m too (arms-guest
// 2026-12-05 16:44, combat.md §13.201): the attack record, its number, the
// Relic's charged state and the box against the proxy's place.
@wrapMethod(MeleeAttackGenericEvents)
protected final func SpawnAttackGameEffect(stateContext: ref<StateContext>, scriptInterface: ref<StateGameScriptInterface>, startPosition: Vector4, middlePosition: Vector4, endPosition: Vector4, time: Float, colliderBox: Vector4, attackData: ref<MeleeAttackData>) -> Bool {
  let spawned = wrappedMethod(stateContext, scriptInterface, startPosition, middlePosition, endPosition, time, colliderBox, attackData);
  if TandemNative.IsStarted() && NotEquals(this.GetAttackType(), EMeleeAttackType.Combo) && IsDefined(scriptInterface.executionOwner as PlayerPuppet) {
    TandemNative.LogDebug(s"weapons: our V's melee attack \(EnumInt(this.GetAttackType())) spawned \(spawned): \(TandemWeapons.AttackText(scriptInterface, stateContext, colliderBox))");
  }
  return spawned;
}

// (probe) The Relic's charged one-punch or grand finale: its target.
@wrapMethod(MeleeStrongAttackEvents)
public final func ApplyRelicMeleewareDamageToTarget(scriptInterface: ref<StateGameScriptInterface>, playerPuppet: wref<GameObject>, target: ref<NPCPuppet>) -> Void {
  wrappedMethod(scriptInterface, playerPuppet, target);
  if TandemNative.IsStarted() && IsDefined(target) && IsDefined(playerPuppet) {
    TandemNative.LogDebug(s"weapons: our V's Relic charged hit queued on \(EntityID.ToDebugStringDecimal(target.GetEntityID())) (proxy \(TandemCombat.ProxyNpc(target.GetGame(), target))), \(Vector4.Distance(target.GetWorldPosition(), playerPuppet.GetWorldPosition())) m off");
  }
}

// Quick melee with a ranged weapon (pistol whip, rifle butt): a state of
// its own in the weapon state machine, not a melee attack state. Effect 201.
@wrapMethod(QuickMeleeEvents)
protected final func OnEnter(stateContext: ref<StateContext>, scriptInterface: ref<StateGameScriptInterface>) -> Void {
  wrappedMethod(stateContext, scriptInterface);
  if (TandemNative.IsStarted() || TandemNative.Recording()) && IsDefined(scriptInterface.executionOwner as PlayerPuppet) {
    TandemNative.SendShot(this.IsLeftWeaponLogic(), 201);
  }
}

public abstract class TandemWeapons {
  // (probe) A melee attack just spawned: its record, number, charge, and
  // the target in the crosshair (a proxy's number and distance) or none.
  public static func AttackText(scriptInterface: ref<StateGameScriptInterface>, stateContext: ref<StateContext>, box: Vector4) -> String {
    let player = scriptInterface.executionOwner;
    let weapon = scriptInterface.owner as WeaponObject;
    let attack = IsDefined(weapon) ? weapon.GetCurrentAttack() : null;
    let record: wref<Attack_Record> = null;
    if IsDefined(attack) {
      record = attack.GetRecord();
    }
    let name = IsDefined(record) ? TandemNames.Of(record.GetID()) : "none";
    let charged = IsDefined(weapon) && weapon.IsCharged();
    let relic = RPGManager.HasStatFlag(player, gamedataStatType.CanUseNewMeleewareAttackSpyTree);
    let target = DefaultTransition.GetTargetObject(scriptInterface);
    let aimed = "no target";
    if IsDefined(target) {
      aimed = s"target \(EntityID.ToDebugStringDecimal(target.GetEntityID())) (proxy \(TandemCombat.ProxyNpc(player.GetGame(), target))) \(Vector4.Distance(target.GetWorldPosition(), player.GetWorldPosition())) m off";
    }
    let number = stateContext.GetIntParameter(n"meleeAttackNumber", true);
    return s"attack \(name), number \(number), charged \(charged), relic perk \(relic), box \(box.X) \(box.Y) \(box.Z), \(aimed)";
  }

  public static func Held(owner: ref<GameObject>, slot: TweakDBID) -> TweakDBID {
    let item = GameInstance.GetTransactionSystem(owner.GetGame()).GetItemInSlot(owner, slot);
    return IsDefined(item) ? ItemID.GetTDBID(item.GetItemID()) : TDBID.None();
  }

  // The very same item, not one of the same record: each gun given to a
  // puppet has a seed of its own (Hold), and two players often own one gun.
  public static func SameItem(a: ItemID, b: ItemID) -> Bool {
    return ItemID.IsValid(a) && ItemID.IsValid(b) && ItemID.GetTDBID(a) == ItemID.GetTDBID(b) && ItemID.GetRngSeed(a) == ItemID.GetRngSeed(b);
  }

  // `item` among the last eight a puppet's hands held. Unique ones alone: a
  // stack's seed is the same for every item of it (loot.md §13.482), so a
  // grenade thrown from its hand would be every such grenade on the ground.
  public static func AddGiven(given: array<ItemID>, item: ItemID) -> array<ItemID> {
    if !Equals(ItemID.GetStructure(item), gamedataItemStructure.Unique) {
      return given;
    }
    if !ItemID.IsValid(item) || TandemWeapons.WasGiven(given, item) {
      return given;
    }
    let kept = given;
    ArrayPush(kept, item);
    if ArraySize(kept) > 8 {
      ArrayErase(kept, 0);
    }
    return kept;
  }

  public static func WasGiven(given: array<ItemID>, item: ItemID) -> Bool {
    for one in given {
      if TandemWeapons.SameItem(one, item) {
        return true;
      }
    }
    return false;
  }

  // The item in that hand (an invalid id: none).
  public static func HeldItem(owner: ref<GameObject>, slot: TweakDBID) -> ItemID {
    let item = GameInstance.GetTransactionSystem(owner.GetGame()).GetItemInSlot(owner, slot);
    return IsDefined(item) ? item.GetItemID() : ItemID.None();
  }

  // `was`, the item a hand held before it is asked for the record `now`,
  // leaves the hand (Hold keeps an item of the same record).
  public static func LeavesHand(was: ItemID, now: TweakDBID) -> Bool {
    return ItemID.IsValid(was) && ItemID.GetTDBID(was) != now;
  }

  // The items a puppet's hands put away at an earlier change, out of its
  // inventory (Hold gives a new item at every draw: a V that swaps weapons
  // for hours left thousands in its puppet). Not at the change itself: the
  // item is still leaving its slot then. Never one a hand holds now. As
  // vanilla's ForceUnequipItemFromPlayer: out of the slot, then RemoveItem.
  // `lastStays` (an NPC's proxy): never the last one of its record, which is
  // left for a later time (`kept`): our game may run that NPC next, and its
  // AI draws its guns by their record from its inventory
  // (AIActionTransactionSystem.GetItemID: a query, any item of it).
  // The oldest goes first: the one that stays may be ours, without what the
  // game put on the NPC's own (its level, a mod), so a gun it drops may be
  // plainer than its owner's.
  public static func Discard(puppet: ref<GameObject>, away: array<ItemID>, lastStays: Bool, out kept: array<ItemID>) -> Int32 {
    let transactions = GameInstance.GetTransactionSystem(puppet.GetGame());
    let right = TandemWeapons.HeldItem(puppet, t"AttachmentSlots.WeaponRight");
    let left = TandemWeapons.HeldItem(puppet, t"AttachmentSlots.WeaponLeft");
    let removed = 0;
    for item in away {
      if item != right && item != left {
        if lastStays && TandemWeapons.CountOf(puppet, ItemID.GetTDBID(item)) < 2 {
          ArrayPush(kept, item);
        } else if transactions.RemoveItem(puppet, item, 1) {
          removed += 1;
        }
      }
    }
    return removed;
  }

  // How many items of that record its inventory holds, the hands' included.
  public static func CountOf(owner: ref<GameObject>, record: TweakDBID) -> Int32 {
    let items: array<wref<gameItemData>>;
    let count = 0;
    GameInstance.GetTransactionSystem(owner.GetGame()).GetItemList(owner, items);
    for item in items {
      let id = item.GetID();
      if ItemID.GetTDBID(id) == record {
        count += item.GetQuantity();
      }
    }
    return count;
  }

  // The item of that record its inventory holds, by its own id (an invalid
  // id: none). A unique item (a weapon, a garment, a launcher round) is never
  // found by an id made again from its record: each has its own seed
  // (research loot.md §13.482). `preview`: the copy a garment is worn by.
  public static func ItemOf(owner: ref<GameObject>, record: TweakDBID, opt preview: Bool) -> ItemID {
    let items: array<wref<gameItemData>>;
    GameInstance.GetTransactionSystem(owner.GetGame()).GetItemList(owner, items);
    for item in items {
      let id = item.GetID();
      if ItemID.GetTDBID(id) == record && Equals(ItemID.HasFlag(id, gameEItemIDFlag.Preview), preview) {
        return id;
      }
    }
    return ItemID.None();
  }

  // A puppet's hands, or an NPC's proxy's (`lastStays`: Discard), about to be
  // asked for `right` and `left`: what they put away before (`away`) is
  // discarded; answers what they put away now, for the next time.
  public static func Shed(puppet: ref<GameObject>, away: array<ItemID>, right: TweakDBID, left: TweakDBID, opt lastStays: Bool) -> array<ItemID> {
    let now: array<ItemID>;
    let discarded = TandemWeapons.Discard(puppet, away, lastStays, now);
    if discarded > 0 {
      TandemNative.LogDebug(s"weapons: \(discarded) item(s) a puppet's hands put away earlier out of its inventory");
    }
    let wasRight = TandemWeapons.HeldItem(puppet, t"AttachmentSlots.WeaponRight");
    let wasLeft = TandemWeapons.HeldItem(puppet, t"AttachmentSlots.WeaponLeft");
    if TandemWeapons.LeavesHand(wasRight, right) {
      ArrayPush(now, wasRight);
    }
    if TandemWeapons.LeavesHand(wasLeft, left) {
      ArrayPush(now, wasLeft);
    }
    return now;
  }

  // Puts `record` in `slot` on the puppet in place of what was there.
  public static func Hold(puppet: ref<GameObject>, slot: TweakDBID, record: TweakDBID) -> Bool {
    let transactions = GameInstance.GetTransactionSystem(puppet.GetGame());
    // Already in that hand, or still spawning there: nothing to do. Asked
    // again meanwhile, the removal below destroyed the item still spawning
    // (RemoveItemFromSlot destroys a pending spawn: engine/presence.md) and
    // the hand stayed empty (a puppet re-armed twice at its spawn).
    if TDBID.IsValid(record) {
      let held = transactions.GetItemInSlot(puppet, slot);
      if IsDefined(held) && ItemID.GetTDBID(held.GetItemID()) == record {
        return true;
      }
      // Any item: a weapon given is a unique item (its own seed), so a query
      // made from the record never names the one spawning.
      if transactions.IsSlotSpawningAnyItem(puppet, slot) {
        return true;
      }
    }
    transactions.RemoveItemFromSlot(puppet, slot);
    if !TDBID.IsValid(record) {
      return true;
    }
    let item = ItemID.FromTDBID(record);
    transactions.GiveItem(puppet, item, 1);
    return transactions.AddItemToSlot(puppet, slot, item);
  }

  // Was this hit of `owner`'s made with the weapon in its left hand (the
  // off hand of a dual wielding V; the arm launcher)?
  public static func ByLeftHand(owner: ref<GameObject>, hitEvent: ref<gameHitEvent>) -> Bool {
    if !IsDefined(owner) || !IsDefined(hitEvent) || !IsDefined(hitEvent.attackData) {
      return false;
    }
    let used: wref<WeaponObject> = hitEvent.attackData.GetWeapon();
    let offHand: wref<WeaponObject> = GameInstance.GetTransactionSystem(owner.GetGame()).GetItemInSlot(owner, t"AttachmentSlots.WeaponLeft") as WeaponObject;
    return IsDefined(used) && IsDefined(offHand) && used == offHand;
  }

  // Do two held items make a V dual wield? The game's own test of two
  // weapons in hand (GameObject.GetDualWieldWeaponNames): both carry the
  // tag the inventory pairs weapons by (RPGManager.GetDualWieldWeaponTag,
  // "DualWield": pistols and revolvers). Read from the records, so before
  // the items have spawned in the hands. An arm launcher or a throwable in
  // the left hand is not a pair.
  public static func IsPair(right: TweakDBID, left: TweakDBID) -> Bool {
    if !TDBID.IsValid(right) || !TDBID.IsValid(left) {
      return false;
    }
    let first = TweakDBInterface.GetItemRecord(right);
    let second = TweakDBInterface.GetItemRecord(left);
    return IsDefined(first) && IsDefined(second) && first.TagsContains(n"DualWield") && second.TagsContains(n"DualWield");
  }

  // A puppet's hands as `dual` says (a body that dual wields, or stopped):
  // what the game's equip states set on V besides the items
  // (EquipCycleInitEvents: the body's `dual_wield` animation wrapper;
  // ScriptedPuppet.OnItemAddedToSlot: each weapon's `RightHand`, `LeftHand`
  // and `dualWield` wrappers, which the weapon's own rig picks its
  // one-handed, mirrored animations by). The puppet's body follows the pose
  // stream either way; the weapons' own animations do not.
  public static func DualWield(puppet: ref<GameObject>, dual: Bool) -> Void {
    AnimationControllerComponent.SetAnimWrapperWeight(puppet, n"dual_wield", dual ? 1.0 : 0.0);
    // The game refreshes these itself when an item lands in a slot of a
    // ScriptedPuppet; again here for an item that was there already.
    AnimationControllerComponent.RefreshDualWieldAnimWrapperWeight(puppet);
  }

  public static func Fire(puppet: ref<GameObject>, left: Bool, effect: Int32) -> Void {
    let slot = left ? t"AttachmentSlots.WeaponLeft" : t"AttachmentSlots.WeaponRight";
    let weapon = GameInstance.GetTransactionSystem(puppet.GetGame()).GetItemInSlot(puppet, slot) as WeaponObject;
    if !IsDefined(weapon) {
      return;
    }
    if effect == 200 || effect == 201 {
      weapon.AI_PlayMeleeAttackSound(effect == 201);
    } else {
      WeaponObject.TriggerWeaponEffects(weapon, IntEnum<gamedataFxAction>(effect));
      // What the game pushes with an NPC's shot and reload besides the
      // effects (AIWeapon.Fire, final.reds:173344; the reload action,
      // 438285): the weapon's own animation event, which its sounds and
      // moving parts hang on.
      if effect == 15 || effect == 16 || effect == 17 {
        AnimationControllerComponent.PushEventToReplicate(weapon, n"Shoot");
      } else if effect == 5 {
        AnimationControllerComponent.PushEventToReplicate(weapon, n"Reload");
      }
    }
  }
}
