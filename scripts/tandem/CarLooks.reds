// The look a vehicle's body is drawn with.
//
// A car of the crowd whose look is the first of a family (`poor_01`, the
// parent of `poor_02` to `poor_05` in the game's appearance files) is drawn
// as any of them, and GetCurrentAppearanceName answers the first: its owner
// said `poor_01` for a van it drew cream, and a partner's copy, spawned as
// said, was red (five cars of a street in two minutes, 2026-12-27; research
// traffic-police.md §13.560). The paint is read from a mesh of the body
// (TandemCarLookTable, generated from the game's files).
public abstract class TandemCarLooks {
  public static func Drawn(body: ref<VehicleObject>) -> CName {
    let look = body.GetCurrentAppearanceName();
    let row = TandemCarLookTable.Row(look);
    if Equals(row, "") {
      return look;
    }
    // The mesh, the looks' common start, then pairs: its paint, the look's end.
    let words = StrSplit(row, " ");
    let paint = TandemCarLooks.Paint(body, StringToName(words[0]));
    let i = 2;
    while i + 1 < ArraySize(words) {
      if Equals(paint, StringToName(words[i])) {
        return StringToName(words[1] + words[i + 1]);
      }
      i += 2;
    }
    return look;
  }

  // The mesh appearance of the body's part named so (none: no such mesh).
  private static func Paint(body: ref<VehicleObject>, part: CName) -> CName {
    for component in body.GetComponents() {
      if Equals(component.GetName(), part) {
        let mesh = component as MeshComponent;
        if IsDefined(mesh) {
          return mesh.meshAppearance;
        }
        let skinned = component as entSkinnedMeshComponent;
        if IsDefined(skinned) {
          return skinned.meshAppearance;
        }
      }
    }
    return n"None";
  }
}
