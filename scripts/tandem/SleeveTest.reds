// (test) A partner's drawn arms under a long sleeve (docs/architecture/
// players.md, "Arm cyberware"): what of them comes through, part by part.
//
//   test sleeves list               each skinned part of the first partner's
//                                   body: its chunks drawn, on or off; and
//                                   whether the game calls its sleeves long
//   test sleeves mask NAME N N ...  these chunks of the part named NAME not
//                                   drawn, its others as they were ("NAME all":
//                                   as they were)
//   test sleeves coat off|on        its outer garment off its body, and on
//                                   again: the game fits the clothes anew

@addField(PlayerPuppet)
public let tandemTestCoat: ItemID;

@addField(PlayerPuppet)
public let tandemTestChunks: array<Uint64>;

@addField(PlayerPuppet)
public let tandemTestChunksOf: array<wref<entSkinnedMeshComponent>>;

public abstract class TandemSleeveTest {
  public static func Command(game: GameInstance, command: String) -> Void {
    let system = TandemSystem.Of(game);
    let players = system.PuppetPlayers();
    if ArraySize(players) == 0 {
      TandemNative.Log("test sleeves: no partner");
      return;
    }
    let body = system.PuppetOf(players[0]);
    if !IsDefined(body) {
      TandemNative.Log("test sleeves: no body");
      return;
    }
    if Equals(command, "list") {
      TandemSleeveTest.List(body as ScriptedPuppet);
    } else if StrBeginsWith(command, "mask ") {
      TandemSleeveTest.Mask(GetPlayer(game), body, StrSplit(StrAfterFirst(command, "mask "), " "));
    } else {
      TandemSleeveTest.Coat(GetPlayer(game), body, Equals(command, "coat on"));
    }
  }

  private static func List(body: ref<ScriptedPuppet>) -> Void {
    TandemNative.Log(s"test sleeves: long \(EquipmentSystemPlayerData.HasLongSleeves(body))");
    for component in body.GetComponents() {
      let mesh = component as entSkinnedMeshComponent;
      if IsDefined(mesh) {
        TandemNative.Log(s"test sleeves: \(component.GetClassName()) \(component.GetName()) \(mesh.meshAppearance) chunks \(mesh.chunkMask) \(component.IsEnabled() ? "on" : "off")");
      }
    }
  }

  private static func Mask(ours: ref<PlayerPuppet>, body: ref<GameObject>, words: array<String>) -> Void {
    let done = 0;
    for component in body.GetComponents() {
      let mesh = component as entSkinnedMeshComponent;
      if IsDefined(mesh) && Equals(NameToString(component.GetName()), words[0]) {
        let mask = TandemSleeveTest.Before(ours, mesh);
        let i = 1;
        while i < ArraySize(words) {
          if NotEquals(words[i], "all") {
            mask = BitSet64(mask, StringToInt(words[i], 0), false);
          }
          i += 1;
        }
        mesh.chunkMask = mask;
        component.RefreshAppearance();
        done += 1;
      }
    }
    TandemNative.Log(s"test sleeves: \(words[0]) masked, \(done) part(s)");
  }

  // Its chunks before the first of our masks.
  private static func Before(ours: ref<PlayerPuppet>, mesh: ref<entSkinnedMeshComponent>) -> Uint64 {
    let i = 0;
    while i < ArraySize(ours.tandemTestChunksOf) {
      if ours.tandemTestChunksOf[i] == mesh {
        return ours.tandemTestChunks[i];
      }
      i += 1;
    }
    ArrayPush(ours.tandemTestChunksOf, mesh);
    ArrayPush(ours.tandemTestChunks, mesh.chunkMask);
    return mesh.chunkMask;
  }

  private static func Coat(ours: ref<PlayerPuppet>, body: ref<GameObject>, on: Bool) -> Void {
    let transactions = GameInstance.GetTransactionSystem(body.GetGame());
    let slot = t"AttachmentSlots.Torso";
    let done = false;
    if on {
      done = transactions.AddItemToSlot(body, slot, ours.tandemTestCoat, true);
    } else {
      let item = transactions.GetItemInSlot(body, slot);
      if IsDefined(item) {
        ours.tandemTestCoat = item.GetItemID();
        done = transactions.RemoveItemFromSlot(body, slot, false);
      }
    }
    TandemNative.Log(s"test sleeves: coat \(on ? "on" : "off") \(done)");
  }
}
