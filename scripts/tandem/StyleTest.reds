// (test) A glamdoc's style on our V, and the scene's pair of colours
// (docs/architecture/players.md, "Arm cyberware"):
//
//   test style KIND N A B   the Nth style (from 0) of KIND (mantis, monowire,
//                           strongarms, launcher), in the Ath and Bth of its
//                           brand's five colours: put on as the glamdoc does
//   test style off          none
//   test scene A B          the scene's pair alone (0xRRGGBB in decimal,
//                           linear), as if our V had a style: what styled
//                           plates with no colours of their own are drawn in
//   test tint off|on        a partner's plates left as they are on our game,
//                           from its next body on; on again by the reset
//   test noon               the world's clock on to the next noon, to judge
//                           colours by (never back; the clock stays there;
//                           from 11 to 14 h it is left alone)
//
// The style is taken off again by the test reset (Back).

@addField(PlayerPuppet)
public let tandemTestStyle: Bool;

public abstract class TandemStyleTest {
  // True: the command was one of ours.
  public static func Command(game: GameInstance, command: String) -> Bool {
    if Equals(command, "test noon") {
      let time = GameInstance.GetTimeSystem(game);
      let day = 86400;
      let now = GameTime.GetSeconds(time.GetGameTime());
      let hour = now % day / 3600;
      if hour < 11 || hour > 13 {
        time.SetGameTimeBySeconds(now + (day + day / 2 - now % day) % day);
      }
      TandemNative.Log(s"test style: noon (it was \(hour) h)");
      return true;
    }
    if StrBeginsWith(command, "test tint ") {
      TandemNative.TestArmTint(!Equals(command, "test tint off"));
      TandemNative.Log(s"test style: a partner's plates \(Equals(command, "test tint off") ? "left as they are" : "in its own colours")");
      return true;
    }
    if !StrBeginsWith(command, "test style ") && !StrBeginsWith(command, "test scene ") {
      return false;
    }
    let player = GetPlayer(game);
    let system = GameInstance.GetScriptableSystemsContainer(game).Get(n"CyberwareCustomizationSystem") as CyberwareCustomizationSystem;
    if !IsDefined(player) || !IsDefined(system) {
      TandemNative.Log("test style: no V");
      return true;
    }
    player.tandemTestStyle = true;
    let words = StrSplit(command, " ");
    if StrBeginsWith(command, "test scene ") {
      if ArraySize(words) == 4 {
        system.TandemTestScene(TandemArmColours.Unpacked(StringToInt(words[2], 0)), TandemArmColours.Unpacked(StringToInt(words[3], 0)));
        TandemNative.Log(s"test style: the scene's pair is \(words[2]) and \(words[3])");
      }
      return true;
    }
    if ArraySize(words) != 6 {
      TandemStyleTest.Off(system);
      TandemNative.Log("test style: none");
      return true;
    }
    TandemStyleTest.On(game, player, system, StringToName(words[2]), StringToInt(words[3], 0), StringToInt(words[4], 0), StringToInt(words[5], 0));
    return true;
  }

  private static func On(game: GameInstance, player: ref<PlayerPuppet>, system: ref<CyberwareCustomizationSystem>, kind: CName, which: Int32, first: Int32, second: Int32) -> Void {
    let found = 0;
    for each in TweakDBInterface.GetRecords(n"UIGlamdocCustomizationItem") {
      let style = each as UIGlamdocCustomizationItem_Record;
      if IsDefined(style) && Equals(style.CyberarmType(), kind) {
        if found == which {
          let id = ItemID.FromTDBID(style.GetID());
          let transactions = GameInstance.GetTransactionSystem(game);
          transactions.GiveItem(player, id, 1);
          let request = new SaveAndApplyCyberwareCustomizationDataRequest();
          request.enabled = true;
          request.customizationItem = transactions.GetItemData(player, id);
          request.switcherName = kind;
          let long = style.LongSleevesCustomizationIndex();
          request.switcherIndex = Cast<Uint32>(long != -1 && EquipmentSystemPlayerData.HasLongSleeves(player) ? long : style.CustomizationIndex());
          request.primaryColorIndex = Cast<Uint8>(first);
          request.secondaryColorIndex = Cast<Uint8>(second);
          system.QueueRequest(request);
          let brand = style.BrandHandle();
          let one = TandemArmColours.Packed(CyberwareCustomizationHelper.GetColorFromBrandData(brand, Cast<Uint8>(first)));
          let two = TandemArmColours.Packed(CyberwareCustomizationHelper.GetColorFromBrandData(brand, Cast<Uint8>(second)));
          TandemNative.Log(s"test style: \(kind) \(which) on, its colours \(one) and \(two)");
          return;
        }
        found += 1;
      }
    }
    TandemNative.Log(s"test style: no \(kind) \(which) (\(found) of them)");
  }

  private static func Off(system: ref<CyberwareCustomizationSystem>) -> Void {
    let saved = system.GetSavedData();
    let request = new SaveAndApplyCyberwareCustomizationDataRequest();
    request.enabled = false;
    request.switcherName = saved.switcherName;
    request.switcherIndex = 0u;
    system.QueueRequest(request);
  }

  // The test reset: our V without the tests' style. (A V that came with one of
  // its own is not given it back: a test save has none.)
  public static func Back(player: ref<PlayerPuppet>) -> Void {
    TandemNative.TestArmTint(true);
    if !IsDefined(player) || !player.tandemTestStyle {
      return;
    }
    player.tandemTestStyle = false;
    let system = GameInstance.GetScriptableSystemsContainer(player.GetGame()).Get(n"CyberwareCustomizationSystem") as CyberwareCustomizationSystem;
    if IsDefined(system) {
      TandemStyleTest.Off(system);
    }
  }
}

@addMethod(CyberwareCustomizationSystem)
public func TandemTestScene(first: Color, second: Color) -> Void {
  this.savedData.enabled = true;
  this.SetCustomizationParameters(true, first, second);
}
