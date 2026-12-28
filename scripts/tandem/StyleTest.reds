// (test) A glamdoc's style on our V, and the scene's pair of colours
// (docs/architecture/players.md, "Arm cyberware"):
//
//   test style KIND N A B   the Nth style (from 0) of KIND (mantis, monowire,
//                           strongarms, launcher), in the Ath and Bth of its
//                           brand's five colours: put on as the glamdoc does
//   test style off          none
//   test style now …        either, asked for at once with the arms out too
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

// A style changes only once V's arms have been away for 3 s: the engine takes a
// drawn arm's parts off by the style of that moment, so one changed before
// leaves the old ones on V, more each time, until the game dies (research
// appearance.md §13.533; a reset did it, 2026-12-28 09:24). `test style` and
// the reset wait for it (TandemStyleWait); arms still out after 20 s: nothing
// is changed, and that is said.

@addField(PlayerPuppet)
public let tandemTestStyle: Bool;

// The style that waits for the arms ("": none), and the looks in a row that saw
// them away.
@addField(PlayerPuppet)
public let tandemStyleNext: String;

public class TandemStyleWait extends DelayCallback {
  public let m_player: wref<PlayerPuppet>;
  public let m_next: String;
  public let m_away: Int32;
  public let m_looks: Int32;

  public func Call() -> Void {
    // (Another was asked for since: this one is over.)
    if !IsDefined(this.m_player) || NotEquals(this.m_player.tandemStyleNext, this.m_next) {
      return;
    }
    this.m_looks += 1;
    this.m_away = TDBID.IsValid(TandemArms.Drawn(this.m_player)) ? 0 : this.m_away + 1;
    if this.m_away < 12 && this.m_looks < 80 {
      TandemStyleWait.Again(this);
      return;
    }
    this.m_player.tandemStyleNext = "";
    if this.m_away < 12 {
      TandemNative.Log("test style: our V's arms are still out after 20 s: its style is not changed");
      return;
    }
    TandemStyleTest.Change(this.m_player, StrBeforeLast(this.m_next, "#"));
  }

  public static func Again(wait: ref<TandemStyleWait>) -> Void {
    GameInstance.GetDelaySystem(wait.m_player.GetGame()).DelayCallback(wait, 0.25, false);
  }
}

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
    // (`now`: asked of the game at once, whatever the arms do: its own wait,
    // TandemArmStyleWait, is what is tried.)
    if StrBeginsWith(command, "test style now ") {
      TandemStyleTest.Change(player, "test style " + StrAfterFirst(command, "test style now "));
      return true;
    }
    TandemStyleTest.Ask(player, command);
    return true;
  }

  // `command` once our V's arms are away; what waited before is dropped.
  private static func Ask(player: ref<PlayerPuppet>, command: String) -> Void {
    let wait = new TandemStyleWait();
    wait.m_player = player;
    wait.m_next = s"\(command)#\(EngineTime.ToFloat(GameInstance.GetEngineTime(player.GetGame())))";
    player.tandemStyleNext = wait.m_next;
    TandemStyleWait.Again(wait);
  }

  // A style waits for our V's arms: the reset is not done before.
  public static func Waits(player: ref<PlayerPuppet>) -> Int32 {
    return IsDefined(player) && NotEquals(player.tandemStyleNext, "") ? 1 : 0;
  }

  public static func Change(player: ref<PlayerPuppet>, command: String) -> Void {
    let game = player.GetGame();
    let system = GameInstance.GetScriptableSystemsContainer(game).Get(n"CyberwareCustomizationSystem") as CyberwareCustomizationSystem;
    if !IsDefined(system) {
      return;
    }
    let words = StrSplit(command, " ");
    if ArraySize(words) != 6 {
      TandemStyleTest.Off(system);
      TandemNative.Log("test style: none");
      return;
    }
    TandemStyleTest.On(game, player, system, StringToName(words[2]), StringToInt(words[3], 0), StringToInt(words[4], 0), StringToInt(words[5], 0));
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
    TandemStyleTest.Ask(player, "test style off");
  }
}

@addMethod(CyberwareCustomizationSystem)
public func TandemTestScene(first: Color, second: Color) -> Void {
  this.savedData.enabled = true;
  this.SetCustomizationParameters(true, first, second);
}
