// scripts/tandem/Objectives.reds outside the game: a guest's pin for the
// host's objective, and what becomes of it when the game drops it.

public abstract class VmStubsObjectives {
  public static func TandemStory_HostPins() -> array<TandemQuestPin> {
    let pins: array<TandemQuestPin>;
    if TandemVmGetInt("objectives pin") == 1 {
      let pin: TandemQuestPin;
      pin.objective = 7u;
      pin.x = 5.0;
      ArrayPush(pins, pin);
    }
    return pins;
  }

  public static func TandemStory_Frozen() -> Bool {
    return TandemVmGetInt("thawed") == 0;
  }

  // story::PinFor's kPinAtPlace: no proxy, no pin of the game's own here.
  public static func TandemStory_PinFor(proxyHere: Bool, ownDistance: Float) -> Int32 {
    return 2;
  }

  // core/src/story.cpp PinLost.
  public static func TandemStory_PinLost(found: Bool, since: Float, again: Int32) -> Bool {
    return !found && again < 5 && since > PowF(2.0, Cast<Float>(again));
  }
}

// The game's queue: an id is always given; "mappins kept" 1: it is taken.
public class VmPinQueue extends MappinSystem {
  public func RegisterMappin(data: MappinData, position: Vector4) -> NewMappinID {
    TandemVmSetInt("registered", TandemVmGetInt("registered") + 1);
    let id: NewMappinID;
    id.value = Cast<Uint64>(TandemVmGetInt("registered"));
    return id;
  }

  public func UnregisterMappin(id: NewMappinID) -> Void {
    TandemVmSetInt("unregistered", TandemVmGetInt("unregistered") + 1);
    TandemVmSetInt("last off", Cast<Int32>(id.value));
  }

  // "mappins kept" 1: the game has them all; "mappin late" N: that one only.
  public func GetMappin(id: NewMappinID) -> ref<IMappin> {
    let late = id.value == Cast<Uint64>(TandemVmGetInt("mappin late"));
    return TandemVmGetInt("mappins kept") == 1 || late ? new PointOfInterestMappin() : null;
  }

  public func SetMappinPosition(id: NewMappinID, position: Vector4) -> Void {}
}

public class TandemVmTestObjectives {
  private static func Guest() -> ref<TandemObjectives> {
    VmScene.Reset();
    TandemVmSet("GetMappinSystem", new VmPinQueue());
    TandemVmSetInt("objectives pin", 1);
    let objectives = new TandemObjectives();
    objectives.Start(GetGameInstance(), new JournalManager());
    return objectives;
  }

  // The pin a full queue dropped is placed again a second later, then after
  // 2, 4, 8 and 16 s, and no more; one the game has is left alone.
  public static func TestDroppedPinPlacedAgain() -> Void {
    let objectives = TandemVmTestObjectives.Guest();
    objectives.GuestTick(10.0);
    TandemVmEqualInt(TandemVmGetInt("registered"), 1, "the host's pin placed");
    objectives.GuestTick(10.5);
    TandemVmEqualInt(TandemVmGetInt("registered"), 1, "not asked again while the game may still take it");
    objectives.GuestTick(11.5);
    TandemVmEqualInt(TandemVmGetInt("registered"), 2, "dropped: placed again");
    objectives.GuestTick(13.0);
    TandemVmEqualInt(TandemVmGetInt("registered"), 2, "the second wait is 2 s");
    objectives.GuestTick(14.0);
    TandemVmEqualInt(TandemVmGetInt("registered"), 3, "then again");
    let i = 0;
    while i < 200 {
      objectives.GuestTick(14.5 + 0.5 * Cast<Float>(i));
      i += 1;
    }
    TandemVmEqualInt(TandemVmGetInt("registered"), 6, "five times in all");
    TandemVmEqualInt(TandemVmGetInt("unregistered"), 5, "each lost one taken back");
  }

  // An ordinary join: the game has the pin; nothing is asked or said again.
  public static func TestPinTakenLeftAlone() -> Void {
    let objectives = TandemVmTestObjectives.Guest();
    TandemVmSetInt("mappins kept", 1);
    let i = 0;
    while i < 100 {
      objectives.GuestTick(10.0 + 0.5 * Cast<Float>(i));
      i += 1;
    }
    TandemVmEqualInt(TandemVmGetInt("registered"), 1, "placed once");
    TandemVmEqualInt(TandemVmGetInt("unregistered"), 0, "never taken back");
    TandemVmAssert(!StrContains(TandemVmGetStr("log"), "dropped"), "nothing said");
  }

  // A pin that was only late, its taking back dropped by the full queue: it
  // comes after the second one is placed, and is taken off.
  public static func TestLatePinTakenOff() -> Void {
    let objectives = TandemVmTestObjectives.Guest();
    objectives.GuestTick(10.0);
    objectives.GuestTick(11.5);
    TandemVmEqualInt(TandemVmGetInt("unregistered"), 1, "the first taken back, the second asked for");
    TandemVmSetInt("mappin late", 1);
    objectives.GuestTick(12.0);
    TandemVmEqualInt(TandemVmGetInt("unregistered"), 2, "the first came all the same");
    TandemVmEqualInt(TandemVmGetInt("last off"), 1, "it, not the second, is taken off");
    TandemVmSetInt("mappin late", 0);
    objectives.GuestTick(12.5);
    TandemVmEqualInt(TandemVmGetInt("unregistered"), 2, "gone: no more");
  }
}
