// (test) A rider of another game's vehicle as it is here: where its body, its
// hips, its seat and its vehicle are in one frame, what of it is switched on,
// and the switches that may bring back one nobody sees (2026-12-27: "drawn", and
// nobody on the bike; "show" brought its rider back).
// "test query rider ID [metres | saddle | hidden]", "npc rider ID WHAT".

@addMethod(VehicleObject)
public final func TandemSeatSlots() -> ref<SlotComponent> {
  return this.FindComponentByName(n"OccupantSlots") as SlotComponent;
}

public abstract class TandemRiderProbe {
  private static func Vehicle(game: GameInstance, body: ref<GameObject>, out slot: CName) -> ref<VehicleObject> {
    let info = GameInstance.GetMountingFacility(game).GetMountingInfoSingleWithObjects(body);
    slot = info.slotId.id;
    return GameInstance.FindEntityByID(game, info.parentId) as VehicleObject;
  }

  // Its hips to its seat, in metres (-1: no such body, seat or slot).
  public static func Saddle(game: GameInstance, body: ref<ScriptedPuppet>) -> Float {
    let slot = n"None";
    let vehicle = IsDefined(body) ? TandemRiderProbe.Vehicle(game, body, slot) : null;
    let seats = IsDefined(vehicle) ? vehicle.TandemSeatSlots() : null;
    let hips: WorldTransform; // assigned on every path: read only when GetSlotTransform filled it
    let seat: WorldTransform; // assigned on every path: read only when GetSlotTransform filled it
    if !IsDefined(seats) || !seats.GetSlotTransform(slot, seat) || !body.GetSlotComponent().GetSlotTransform(n"Hips", hips) {
      return -1.0;
    }
    return Vector4.Distance(WorldPosition.ToVector4(WorldTransform.GetWorldPosition(hips)), WorldPosition.ToVector4(WorldTransform.GetWorldPosition(seat)));
  }

  private static func At(at: Vector4) -> String {
    return s"(\(FloatToStringPrec(at.X, 2)), \(FloatToStringPrec(at.Y, 2)), \(FloatToStringPrec(at.Z, 2)))";
  }

  public static func Where(game: GameInstance, body: ref<ScriptedPuppet>) -> String {
    let slot = n"None";
    let vehicle = TandemRiderProbe.Vehicle(game, body, slot);
    let bones = TandemNpcs.Bones(body);
    let ours = GetPlayer(game).GetWorldPosition();
    let line = s"body \(TandemRiderProbe.At(body.GetWorldPosition())), hips \(bones.X) and head \(bones.Y) m over it, \(Vector4.Distance(ours, body.GetWorldPosition())) m from our V; hips \(TandemRiderProbe.Saddle(game, body)) m from \(NameToString(slot))";
    if IsDefined(vehicle) {
      line += s"; vehicle \(TandemRiderProbe.At(vehicle.GetWorldPosition()))";
    }
    return line + s"; away \(TandemVisibility.IsAway(body)), meshes hidden \(body.tandemMeshesHidden), in a workspot \(GameInstance.GetWorkspotSystem(game).IsActorInWorkspot(body)), attached \(body.IsAttached()), look \(NameToString(body.GetCurrentAppearanceName()))";
  }

  // Its components that draw something: how many are on, and each.
  public static func Parts(body: ref<Entity>) -> String {
    let all = 0;
    let on = 0;
    let names = "";
    for component in body.GetComponents() {
      if IsDefined(component as IVisualComponent) {
        all += 1;
        let enabled = component.IsEnabled();
        on += enabled ? 1 : 0;
        names += s" \(NameToString(component.GetName())):\(NameToString(component.GetClassName()))\(enabled ? "" : ":OFF")";
      }
    }
    return s"\(on) of \(all) on:\(names)";
  }

  public static func Command(game: GameInstance, npcs: ref<TandemNpcs>, words: String) -> Void {
    let npc = Cast<Uint32>(StringToInt(StrBeforeFirst(words, " "), 0));
    let what = StrAfterFirst(words, " ");
    let body = GameInstance.FindEntityByID(game, npcs.ProxyEntity(npc)) as ScriptedPuppet;
    if !IsDefined(body) {
      TandemNative.Log(s"npc rider: \(npc) has no body here");
      return;
    }
    TandemRiderProbe.Try(game, body, what);
    TandemNative.Log(s"npc rider: \(npc) \(what): \(TandemRiderProbe.Where(game, body))");
    if Equals(what, "list") {
      TandemNative.Log(s"npc rider: \(npc) parts \(TandemRiderProbe.Parts(body))");
    }
  }

  // script logic: a test command's switches, each one call of the engine
  private static func Try(game: GameInstance, body: ref<ScriptedPuppet>, what: String) -> Void {
    let slot = n"None";
    let vehicle = TandemRiderProbe.Vehicle(game, body, slot);
    switch what {
      case "show":
        TandemElsewhere.HideBody(game, body, false);
        break;
      case "again":
        TandemVisibility.Absent(game, body, true, false, true);
        TandemVisibility.Absent(game, body, false);
        break;
      case "toggle":
        for component in body.GetComponents() {
          if IsDefined(component as IVisualComponent) && component.IsEnabled() {
            component.Toggle(false);
            component.Toggle(true);
          }
        }
        break;
      case "awake":
        GameObject.ToggleForcedVisibilityInAnimSystemEvent(body, n"tandem_probe", true);
        break;
      case "look":
        body.ScheduleAppearanceChange(body.GetCurrentAppearanceName());
        break;
      case "out":
        TandemVehicles.LeaveSeatSpot(game, body, IsDefined(vehicle) ? vehicle.GetEntityID() : EntityID.FromHash(0ul));
        break;
      case "in":
        TandemVehicles.SeatSpot(game, body, vehicle, slot);
        break;
    }
  }
}
