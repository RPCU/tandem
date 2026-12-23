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
    return true;
  }

  // story::PinFor's kPinAtPlace: no proxy, no pin of the game's own here.
  public static func TandemStory_PinFor(proxyHere: Bool, ownDistance: Float) -> Int32 {
    return 2;
  }

  // core/src/story.cpp PinLost.
  public static func TandemStory_PinLost(found: Bool, since: Float, again: Int32) -> Bool {
    return !found && since > 1.0 && again < 5;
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
  }

  public func GetMappin(id: NewMappinID) -> ref<IMappin> {
    return TandemVmGetInt("mappins kept") == 1 ? new PointOfInterestMappin() : null;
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

  // The pin a full queue dropped is placed again a second later, at most
  // five times; one the game has is left alone.
  public static func TestDroppedPinPlacedAgain() -> Void {
    let objectives = TandemVmTestObjectives.Guest();
    objectives.GuestTick(10.0);
    TandemVmEqualInt(TandemVmGetInt("registered"), 1, "the host's pin placed");
    objectives.GuestTick(10.5);
    TandemVmEqualInt(TandemVmGetInt("registered"), 1, "not asked again while the game may still take it");
    objectives.GuestTick(11.5);
    TandemVmEqualInt(TandemVmGetInt("registered"), 2, "dropped: placed again");
    TandemVmSetInt("mappins kept", 1);
    objectives.GuestTick(14.0);
    TandemVmEqualInt(TandemVmGetInt("registered"), 2, "taken: left alone");
    TandemVmSetInt("mappins kept", 0);
    let i = 0;
    while i < 20 {
      objectives.GuestTick(16.0 + 2.0 * Cast<Float>(i));
      i += 1;
    }
    TandemVmEqualInt(TandemVmGetInt("registered"), 6, "five times in all");
    TandemVmEqualInt(TandemVmGetInt("unregistered"), 5, "each lost one taken back");
  }
}
