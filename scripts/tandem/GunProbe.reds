// (test) puppet hands [N]: where a partner's puppet holds its gun, against
// the hands the body is drawn with (a seated passenger's pistol floated
// 40 cm off its hands, gunfight-29, 2026-12-23). One line per hand and
// slot, one for the weapon (its root, its muzzle, each placed component),
// one for the seat: each point in the puppet's own frame (metres right,
// forward, up of its feet) and the distances that tell which pose places
// the gun. N: the player's number; none: the newest puppet.
public abstract class TandemGunProbe {
  public static func Run(system: ref<TandemSystem>, command: String) -> Void {
    let wanted = StrLen(command) > 13 ? Cast<Uint32>(StringToInt(StrAfterFirst(command, "puppet hands "), 0)) : 0u;
    let body: ref<ScriptedPuppet> = null;
    let player = 0u;
    let i = ArraySize(system.m_puppets) - 1;
    while i >= 0 && !IsDefined(body) {
      let entry = system.m_puppets[i];
      if wanted == 0u || entry.player == wanted {
        body = GameInstance.GetDynamicEntitySystem().GetEntity(entry.id) as ScriptedPuppet;
        player = entry.player;
      }
      i -= 1;
    }
    if !IsDefined(body) {
      TandemNative.Log(s"puppet hands: no puppet\(wanted == 0u ? "" : s" of player \(wanted)")");
      return;
    }
    let game = system.GetGameInstance();
    let feet = body.GetWorldPosition();
    let slots = body.GetSlotComponent();
    let right = TandemGunProbe.Slot(slots, n"RightHand");
    let left = TandemGunProbe.Slot(slots, n"LeftHand");
    let weaponSlot = TandemGunProbe.Slot(slots, n"WeaponRight");
    let saidRight = TandemGunProbe.Say(body, feet, right);
    let saidLeft = TandemGunProbe.Say(body, feet, left);
    let saidSlot = TandemGunProbe.Say(body, feet, weaponSlot);
    let slotOff = TandemGunProbe.Apart(weaponSlot, right);
    TandemNative.Log(s"puppet hands: player \(player): hand R \(saidRight), hand L \(saidLeft), slot WeaponRight \(saidSlot); WeaponRight-hand R \(slotOff)");
    let item = GameInstance.GetTransactionSystem(game).GetItemInSlot(body, t"AttachmentSlots.WeaponRight");
    if !IsDefined(item) {
      TandemNative.Log(s"puppet hands: player \(player): nothing in AttachmentSlots.WeaponRight");
    } else {
      TandemGunProbe.SayItem(body, feet, item, right, weaponSlot, player);
    }
    TandemGunProbe.SaySeat(game, body, player);
  }

  // A slot of the body in the world; w 0: the slot was not read.
  private static func Slot(slots: ref<SlotComponent>, name: CName) -> Vector4 {
    let transform = WorldTransform();
    if !IsDefined(slots) || !slots.GetSlotTransform(name, transform) {
      return Vector4(0.0, 0.0, 0.0, 0.0);
    }
    let at = WorldPosition.ToVector4(WorldTransform.GetWorldPosition(transform));
    at.W = 1.0;
    return at;
  }

  // A point in the body's frame: right, forward, up of its feet.
  private static func Say(body: ref<GameObject>, feet: Vector4, at: Vector4) -> String {
    if at.W == 0.0 {
      return "none";
    }
    let off = at - feet;
    let r = Vector4.Dot(off, body.GetWorldRight());
    let f = Vector4.Dot(off, body.GetWorldForward());
    let u = Vector4.Dot(off, body.GetWorldUp());
    return s"(\(FloatToStringPrec(r, 2)), \(FloatToStringPrec(f, 2)), \(FloatToStringPrec(u, 2)))";
  }

  private static func Apart(a: Vector4, b: Vector4) -> String {
    if a.W == 0.0 || b.W == 0.0 {
      return "none";
    }
    return s"\(FloatToStringPrec(Vector4.Distance(a, b), 2)) m";
  }

  // The weapon: its root, its muzzle (a slot on its own animated bones: where
  // its mesh is drawn), each placed component and what it is bound to.
  private static func SayItem(body: ref<GameObject>, feet: Vector4, item: ref<ItemObject>, hand: Vector4, weaponSlot: Vector4, player: Uint32) -> Void {
    let root = item.GetWorldPosition();
    root.W = 1.0;
    let muzzle = Vector4(0.0, 0.0, 0.0, 0.0);
    let weapon = item as WeaponObject;
    if IsDefined(weapon) {
      muzzle = Transform.GetPosition(weapon.GetMuzzleSlotWorldTransform());
      muzzle.W = Vector4.IsXYZZero(muzzle) ? 0.0 : 1.0;
    }
    let name = TandemNames.Of(ItemID.GetTDBID(item.GetItemID()));
    let attached = item.IsAttached();
    let saidRoot = TandemGunProbe.Say(body, feet, root);
    let saidMuzzle = TandemGunProbe.Say(body, feet, muzzle);
    let rootSlot = TandemGunProbe.Apart(root, weaponSlot);
    let rootHand = TandemGunProbe.Apart(root, hand);
    let muzzleHand = TandemGunProbe.Apart(muzzle, hand);
    let muzzleRoot = TandemGunProbe.Apart(muzzle, root);
    TandemNative.Log(s"puppet hands: player \(player): weapon \(name) attached \(attached), root \(saidRoot), muzzle \(saidMuzzle); root-WeaponRight \(rootSlot), root-hand R \(rootHand), muzzle-hand R \(muzzleHand), muzzle-root \(muzzleRoot)");
    let components = item.GetComponents();
    let parts = "";
    for component in components {
      let placed = component as IPlacedComponent;
      if IsDefined(placed) {
        let at = Matrix.GetTranslation(placed.GetLocalToWorld());
        at.W = 1.0;
        let binding = placed.parentTransform;
        let bound = IsDefined(binding) ? NameToString(binding.bindName) : "-";
        parts = parts + s" \(NameToString(placed.GetName()))[\(NameToString(placed.GetClassName()))<-\(bound)] \(TandemGunProbe.Say(body, feet, at))";
      }
    }
    TandemNative.Log(s"puppet hands: player \(player): weapon parts:\(parts)");
  }

  // The seat as the game's own NPC passenger data reads it
  // (VehicleComponent.GetVehicleNPCData: side 1 left, 2 right) and what the
  // weapon was told of its owner (WeaponObject.SendWeaponOwnerVehicleData).
  private static func SaySeat(game: GameInstance, body: ref<GameObject>, player: Uint32) -> Void {
    let mounted = VehicleComponent.IsMountedToVehicle(game, body);
    let info = GameInstance.GetMountingFacility(game).GetMountingInfoSingleWithObjects(body);
    let slot = info.slotId.id;
    let side = 0;
    if Equals(slot, n"seat_front_left") || Equals(slot, n"seat_back_left") {
      side = 1;
    } else if Equals(slot, n"seat_front_right") || Equals(slot, n"seat_back_right") {
      side = 2;
    }
    let ownerDriver = VehicleComponent.IsDriver(game, body);
    TandemNative.Log(s"puppet hands: player \(player): seat \(NameToString(slot)), mounted \(mounted), isDriver \(VehicleComponent.IsDriverSlot(slot)), side \(side); the weapon's owner data now: isOwnerMountedToVehicle \(mounted), isOwnerDriver \(ownerDriver) (the combat mode: the last 'wheels: player \(player)'s weapons in vehicle' line)");
  }
}
