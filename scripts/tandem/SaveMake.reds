// (test) What the library's saves are made with (tools/saves, `make-*`
// recipes; docs/architecture/saves-library.md):
//
//   test make build NAME  our V made one of the game's own builds
//                         (gamedataBuildType's names: level,
//                         attributes, perks, weapons, cyberware, quickhacks),
//                         as the game's debug menu does (SetProgressionBuild,
//                         m_isDebug: what V was goes, what it carries stays)
//   test make car RECORD  that car V's own, as a purchase gives it
//                         (EnablePlayerVehicle)
//   test make hour H      the world's clock set to H:00
//   test make save        a quick save, the game's own; the answer comes as
//                         `test make: the save was written` or `failed`
//
// Only on a test game (tandem.ini's `test = on`); `save` only with
// `saves = on` there, since a test game never saves otherwise.
public class TandemSaveMake {
  // True: the command was one of ours.
  public static func Command(system: ref<TandemSystem>, command: String) -> Bool {
    if !StrBeginsWith(command, "test make ") {
      return false;
    }
    let game = system.GetGameInstance();
    let player = GetPlayer(game);
    let what = StrAfterFirst(command, "test make ");
    if !Equals(TandemNative.Setting("test"), "on") || !IsDefined(player) {
      TandemNative.Log("test make: not a test game, or no V");
    } else if StrBeginsWith(what, "build ") {
      TandemSaveMake.Build(game, player, StrAfterFirst(what, "build "));
    } else if StrBeginsWith(what, "hour ") {
      let hour = StringToInt(StrAfterFirst(what, "hour "));
      GameInstance.GetTimeSystem(game).SetGameTimeByHMS(hour, 0, 0, n"TandemTest");
      TandemNative.Log(s"test make: hour \(hour)");
    } else if StrBeginsWith(what, "car ") {
      let car = StrAfterFirst(what, "car ");
      let owned = GameInstance.GetVehicleSystem(game).EnablePlayerVehicle(car, true, false);
      TandemNative.Log(s"test make: car \(car) owned \(owned)");
    } else if Equals(what, "save") {
      TandemSaveMake.Save(system);
    } else {
      TandemNative.Log(s"test make: no such thing: \(what)");
    }
    return true;
  }

  private static func Build(game: GameInstance, player: ref<PlayerPuppet>, name: String) -> Void {
    let number = Cast<Int32>(EnumValueFromString("gamedataBuildType", name));
    if number < 0 || !IsDefined(TweakDBInterface.GetProgressionBuildRecord(TDBID.Create(s"ProgressionBuilds.\(name)"))) {
      TandemNative.Log(s"test make: no build \(name)");
      return;
    }
    let request = new SetProgressionBuild();
    request.Set(player, IntEnum<gamedataBuildType>(number));
    request.m_isDebug = true;
    GameInstance.GetScriptableSystemsContainer(game).Get(n"PlayerDevelopmentSystem").QueueRequest(request);
    TandemNative.Log(s"test make: build \(name) asked for");
  }

  private static func Save(system: ref<TandemSystem>) -> Void {
    if Equals(TandemNative.Setting("saves"), "off") {
      TandemNative.Log("test make: saves = off: no save");
      return;
    }
    let locks: array<gameSaveLock>;
    if GameInstance.IsSavingLocked(system.GetGameInstance(), locks) {
      TandemNative.Log(s"test make: the game holds saving back: \(ArraySize(locks)) lock(s)");
      return;
    }
    let handler = GameInstance.GetSystemRequestsHandler();
    if !IsDefined(system.m_saveMake) {
      system.m_saveMake = new TandemSaveMake();
      handler.RegisterToCallback(n"OnSavingComplete", system.m_saveMake, n"OnSavingComplete");
    }
    TandemNative.Log("test make: quick save asked");
    handler.QuickSave();
  }

  protected cb func OnSavingComplete(success: Bool, locks: array<gameSaveLock>) -> Bool {
    if success {
      TandemNative.Log("test make: the save was written");
    } else {
      TandemNative.Log("test make: the save failed");
    }
  }
}
