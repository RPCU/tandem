// Test only (`test query parts`): what is there to see of a partner's puppet,
// so that a scenario fails when a pose, a seat or a revive takes some of it
// away: a downed one lost its clothes, head and arms in a workspot, and every
// check but a person's eyes passed (revive-game, 2026-12-24).

public abstract class TandemPuppetParts {
  // "meshes N worn M: ITEMS" of the first partner's puppet ("none": no body):
  // its own shown meshes, and the items in its slots, what its hands hold
  // left out (they change on their own). The meshes' names go to the log.
  public static func Of(game: GameInstance, system: ref<TandemSystem>) -> String {
    for player in system.PuppetPlayers() {
      let body = system.PuppetOf(player);
      if IsDefined(body) {
        return s"\(TandemPuppetParts.Meshes(body, player)) \(TandemPuppetParts.Worn(game, body))";
      }
    }
    return "none";
  }

  private static func Meshes(body: ref<GameObject>, player: Uint32) -> String {
    let shown = 0;
    let names = "";
    for component in body.GetComponents() {
      if IsDefined(component as IVisualComponent) && component.IsEnabled() {
        shown += 1;
        names += s" \(NameToString(component.GetName()))";
      }
    }
    TandemNative.Log(s"puppet parts: player \(player)'s meshes:\(names)");
    return s"meshes \(shown)";
  }

  private static func Worn(game: GameInstance, body: ref<GameObject>) -> String {
    let transactions = GameInstance.GetTransactionSystem(game);
    let items: array<wref<gameItemData>>;
    transactions.GetItemList(body, items);
    let worn = 0;
    let names = "";
    for data in items {
      let id = data.GetID();
      let record = ItemID.GetTDBID(id);
      let slot = TandemOutfit.SlotOf(record);
      let hand = slot == t"AttachmentSlots.WeaponRight" || slot == t"AttachmentSlots.WeaponLeft";
      if TDBID.IsValid(slot) && !hand && TandemWeapons.Held(body, slot) == record {
        worn += 1;
        names += s" \(TandemNames.Of(record))";
      }
    }
    return s"worn \(worn):\(names)";
  }
}
