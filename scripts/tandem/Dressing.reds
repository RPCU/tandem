// A new body shown once it is dressed (docs/architecture/players.md): the
// parts of V's body, its hair and its clothes come one after another, and
// stand still with the world: a partner who had just joined stood naked and
// bald under our pause menu (2026-12-24). Hidden from the tick its look is put
// on (PuppetVisibility.reds, reason n"undressed": its meshes, never its marker
// nor its name) until its clothes are on it, and not longer than core's
// puppets::DressStep says; shown at once when it is seated, down, hit or
// fires.
public abstract class TandemDressing {
  // Its look was just put on this body: hidden if it is its first (`had`: it
  // had one).
  public static func Begin(system: ref<TandemSystem>, puppet: ref<TandemPuppet>, had: Bool) -> Void {
    if had || !puppet.bodyOn {
      return;
    }
    puppet.undressed = true;
    puppet.undressedAt = system.WorldNow();
    TandemVisibility.Hide(system.GetGameInstance(), puppet.player, n"undressed", 0.0);
  }

  // Each tick (TandemPuppetDriving.DriveLook).
  public static func Drive(system: ref<TandemSystem>, puppet: ref<TandemPuppet>) -> Void {
    if !puppet.undressed {
      return;
    }
    let body = GameInstance.GetDynamicEntitySystem().GetEntity(puppet.id) as GameObject;
    let waited = system.WorldNow() - puppet.undressedAt;
    let needed = EntityID.IsDefined(puppet.seatedIn) || puppet.wantsSeat || TandemNative.RemoteLife(puppet.player) != 0;
    let step = TandemPuppetRules.DressStep(TandemDressing.On(body, puppet.worn), waited, puppet.again, needed);
    if step == 0 {
      return;
    }
    TandemDressing.End(system, puppet);
    if step == 2 {
      TandemDegraded.Fallback("clothes late", s"player \(puppet.player): shown \(waited) s after its look, its clothes not all on");
    } else {
      TandemNative.Log(s"player \(puppet.player): shown \(waited) s after its look (\(needed ? "seated or down" : "its clothes on"))");
    }
  }

  // This player's puppet is hit, or fires: seen from now on.
  public static func Needed(system: ref<TandemSystem>, player: Uint32) -> Void {
    for puppet in system.m_puppets {
      if puppet.player == player && puppet.undressed {
        TandemDressing.End(system, puppet);
        TandemNative.Log(s"player \(player): shown before its clothes: it is in a fight");
      }
    }
  }

  // A second after it is shown, once: its player's head alone on it, or our
  // V's under it.
  public static func CheckHead(system: ref<TandemSystem>, puppet: ref<TandemPuppet>) -> Void {
    if puppet.headAt <= 0.0 || system.WorldNow() < puppet.headAt {
      return;
    }
    puppet.headAt = 0.0;
    let body = GameInstance.GetDynamicEntitySystem().GetEntity(puppet.id) as GameObject;
    if !IsDefined(body) {
      return;
    }
    let twice = TandemPuppetParts.TwoHeads(body);
    if NotEquals(twice, "") {
      TandemDegraded.Fallback("look twice", s"player \(puppet.player): its body wears two looks, these parts twice:\(twice)");
    } else {
      TandemNative.Log(s"player \(puppet.player): one look on its body");
    }
  }

  private static func End(system: ref<TandemSystem>, puppet: ref<TandemPuppet>) -> Void {
    puppet.undressed = false;
    puppet.headAt = system.WorldNow() + 1.0;
    TandemVisibility.Show(system.GetGameInstance(), puppet.player, n"undressed", 0.0);
  }

  // Each garment asked for is in its slot, and the body has as many garment
  // parts at least (a garment's are the body's own components,
  // docs/research/engine/appearance.md). One that has no slot here is not
  // waited for.
  public static func On(body: ref<GameObject>, worn: array<TweakDBID>) -> Bool {
    if !IsDefined(body) {
      return false;
    }
    let slots: array<TweakDBID>;
    for record in worn {
      let slot = TandemOutfit.SlotOf(record);
      if TDBID.IsValid(slot) && !ArrayContains(slots, slot) {
        if !ItemID.IsValid(TandemWeapons.HeldItem(body, slot)) {
          return false;
        }
        ArrayPush(slots, slot);
      }
    }
    return TandemDressing.Garments(body) >= ArraySize(slots);
  }

  public static func Garments(body: ref<GameObject>) -> Int32 {
    let count = 0;
    for component in body.GetComponents() {
      if Equals(component.GetClassName(), n"entGarmentSkinnedMeshComponent") {
        count += 1;
      }
    }
    return count;
  }
}
