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

  // How many parts of a head are on the body twice, its head itself among them
  // (every V's look has one `ht_000_…__basehead`): two looks one over the
  // other, as our own V's was under a partner of its sex (2026-12-26). Named in
  // the answer: "" when there is one head.
  public static func TwoHeads(body: ref<GameObject>) -> String {
    let once: array<CName>;
    let twice = "";
    let heads = 0;
    for component in body.GetComponents() {
      let name = component.GetName();
      let text = NameToString(name);
      if StrBeginsWith(text, "ht_") || StrBeginsWith(text, "hh_") || StrBeginsWith(text, "MorphTargetSkinnedMesh") {
        heads += StrBeginsWith(text, "ht_000_") ? 1 : 0;
        if ArrayContains(once, name) {
          twice += s" \(text)";
        } else {
          ArrayPush(once, name);
        }
      }
    }
    return heads > 1 ? twice : "";
  }

  // "spot N hips H head H" of the first partner's puppet ("none": no body):
  // 1 when the engine holds it in a workspot, and how high over its feet its
  // hips and head are drawn (metres; -1: no such slot). A workspot under a
  // pose stream is entered and shows nothing (puppet-whole, 2026-12-24).
  public static func Lies(game: GameInstance, system: ref<TandemSystem>) -> String {
    for player in system.PuppetPlayers() {
      let body = system.PuppetOf(player) as ScriptedPuppet;
      if IsDefined(body) {
        let spot = GameInstance.GetWorkspotSystem(game).IsActorInWorkspot(body) ? 1 : 0;
        return s"spot \(spot) hips \(FloatToStringPrec(TandemPuppetParts.Height(body, n"Hips"), 2)) head \(FloatToStringPrec(TandemPuppetParts.Height(body, n"Head"), 2))";
      }
    }
    return "none";
  }

  public static func Height(body: ref<ScriptedPuppet>, slot: CName) -> Float {
    let slots = body.GetSlotComponent();
    let transform: WorldTransform; // assigned on every path: read only when GetSlotTransform filled it
    if !IsDefined(slots) || !slots.GetSlotTransform(slot, transform) {
      return -1.0;
    }
    let at = WorldPosition.ToVector4(WorldTransform.GetWorldPosition(transform));
    let feet = body.GetWorldPosition();
    return at.Z - feet.Z;
  }

  // `pose pause on|off`: the first partner's pose stream held off its puppet
  // (its own workspot or idle shows), as a private scene does. Gone with
  // that partner (plugin Story, StoryInbound::Kind::Left).
  public static func Pause(system: ref<TandemSystem>, on: Bool) -> Void {
    for player in system.PuppetPlayers() {
      TandemStory.PausePose(player, on);
      TandemNative.Log(s"pose pause: player \(player)'s poses \(on ? "held off its puppet" : "shown again")");
      return;
    }
    TandemNative.Log("pose pause: no partner here");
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
